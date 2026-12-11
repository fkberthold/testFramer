#!/usr/bin/env bats
# The measure watch (testFramer-6w8.24). After each merge, and from the
# health check, watch.py checks that each measure saw the merged tests and
# keeps a row a fault in .framer/logs/watch/faults.tsv. A known fault gets
# one scripted repair as a framer.sh job, then its measure reruns. A fault
# with no repair, or one its repair didn't fix, raises a measure-fault
# block. In smoke run cc-smoke-1 the per-merge preflight failed at T+41,
# the harness held 1 test file while 8 beads had merged, and wrap printed
# "not measured". Stand-ins take the place of mutinc.sh, npm and bd.

bats_require_minimum_version 1.5.0

setup() {
  SK="$BATS_TEST_DIRNAME"
  WP="$SK/watch.py"
  D="$BATS_TEST_TMPDIR"
  R="$D/root"
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  git init -q -b main "$R"
  mkdir -p "$R/sut/lib" "$R/harness/unit"
  printf 'x = 1\n' > "$R/sut/lib/a.py"
  printf '.framer/\n' > "$R/.gitignore"
  git -C "$R" add -A
  git -C "$R" commit -qm "Import SUT"
  git -C "$R" tag sut-import
  F="$R/.framer" I="$R/.framer/logs/mutation/inc" J="$R/.framer/logs/jobs"
  mkdir -p "$J" "$F/gain" "$I"
  printf 'CHECK_STOP=75\nUNREAD_CAP=2\nBUILD_START=%s\n' "$(( $(date +%s) - 600 ))" > "$F/run.env"
  # mutinc.sh: logs each call. Its preflight passes once $PASS exists and
  # then lists main's tests in a new preflight folder. Its merge job marks
  # every merge on main processed.
  export FRAMER_MUTINC="$D/mutinc" CALLS="$D/calls" PASS="$D/pass" TRACE="$SK/trace.py"
  cat > "$FRAMER_MUTINC" <<'SH'
#!/usr/bin/env bash
echo "$1 $2" >> "$CALLS"
I=$2/.framer/logs/mutation/inc
case $1 in
  preflight)
    [[ -e $PASS ]] || { echo "mutinc: FAILED: preflight: still"; exit 1; }
    rm -f "$I/broken"
    p=$I/preflight/$(( $(date +%s) + 1 ))-$$
    mkdir -p "$p" && python3 "$TRACE" tests "$2" > "$p/tests.tsv"
    echo "mutinc: preflight: ok" ;;
  merge)
    git -C "$2" log main --first-parent --merges --format=%H | awk -v OFS='\t' '{ print NR, $1, "b", 0, "-", 0 }' >> "$I/merges.tsv"
    echo "mutinc: job done" ;;
esac
SH
  chmod +x "$FRAMER_MUTINC"
  # npm: makes the install folder and logs the call.
  export FRAMER_NPM="$D/npm" NPMLOG="$D/npm.log"
  printf '#!/usr/bin/env bash\necho "$*" >> "$NPMLOG"\nwhile [[ $1 != --prefix ]]; do shift; done\nmkdir -p "$2/node_modules"\n' > "$FRAMER_NPM"
  chmod +x "$FRAMER_NPM"
  # bd: shows any bead but a fix bead, and logs the rest.
  export BDLOG="$D/bd.log"
  mkdir -p "$D/bin"
  cat > "$D/bin/bd" <<'SH'
#!/usr/bin/env bash
echo "bd $*" >> "$BDLOG"
case $1 in
  show)
    [[ $2 == *-fix* ]] && exit 1
    printf '[{"id": "%s", "title": "Parse round trip", "labels": ["test", "awaiting-read"], "priority": 2, "description": "Round trip.\\n\\nFiles: harness/component/parse.test.js"}]\n' "$2" ;;
esac
SH
  chmod +x "$D/bin/bd"
  PATH="$D/bin:$PATH"
  export FRAMER_HEALTH_DISK_PCT=100
  cd "$R" || return 1
}

teardown() {
  local f
  # Each job leads its own process group.
  for f in "$J"/*.pid; do [[ -f $f ]] && kill -- "-$(cat "$f")" 2>/dev/null || true; done
}

wch() { python3 "$WP" check "$R"; }
fr() { bash "$SK/framer.sh" "$@"; }
state() { awk -F'\t' -v f="$1" '$2 == f { print $5 }' "$F/logs/watch/faults.tsv"; }
blk() { awk -F'\t' -v s="$1" '$3 == s && $4 == "measure-fault" { print $5 "\t" $6 "\t" $7 }' "$F/blocks.tsv"; }
waitjob() { fr job wait "$1" 30 > /dev/null; }

# merge_bead ID PATH=TEXT...: a bead branch that writes each file, merged
# as the gate does, AT seconds ago (default now).
merge_bead() {
  local id=$1 a
  shift
  git checkout -q -b "bead/$id" main
  for a in "$@"; do
    mkdir -p "$(dirname "${a%%=*}")"
    printf '%b\n' "${a#*=}" > "${a%%=*}"
    git add "${a%%=*}"
  done
  git commit -qm "$id"
  git checkout -q main
  GIT_COMMITTER_DATE="@$(( $(date +%s) - ${AT:-0} ))" git merge -q --no-ff -m "Merge $id: $id" "bead/$id"
}

# A JS harness whose packages js-deps.sh installed into the copy once.
js_harness() {
  printf '{"name": "harness", "private": true}\n' > harness/package.json
  git add harness && git commit -qm "harness package"
  mkdir -p "$I/deps/js/node_modules"
  sha1sum < harness/package.json | cut -c1-40 > "$I/deps/js/.js-deps.sha"
}

# pf_fail LOG WHY: a failed preflight as mutinc.sh leaves it, its run log
# and its inc/broken line.
pf_fail() {
  local p
  p="$I/preflight/$(date +%s)-1"
  mkdir -p "$p"
  printf '%s\n' "$1" > "$p/run.log"
  : > "$p/tests.tsv"
  echo "$(date +%s) mutation: preflight: 1 of 1 merged tests don't pass unmutated in the copy: harness/e2e/prop.test.mjs::prop holds (failed: $2), see $p/check.txt" >> "$I/broken"
}

@test "check: merged tests under harness/ that every measure saw give no fault, and print nothing" {
  merge_bead framer-unit-a 'harness/unit/test_a.py=def test_a():\n    assert 1'
  run wch
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ -z "$(grep -v '^#' "$F/logs/watch/faults.tsv")" ]
  [ ! -e "$F/blocks.tsv" ]
}

@test "preflight: a missing JS package gets one repair job, a js-deps reinstall into the copy then mutinc.sh preflight, and a pass marks it repaired with no block" {
  js_harness
  pf_fail "Error [ERR_MODULE_NOT_FOUND]: Cannot find package 'fast-check' imported from /x/prop.test.mjs" "Cannot find package fast-check"
  touch "$PASS"
  run wch
  [ "$status" -eq 0 ]
  [[ $output == *"watch: mutation:preflight open: The per-merge mutation preflight failed: 1 of 1 merged tests"* ]]
  [[ $output == *"watch: mutation:preflight repair started as job watch-mutation-preflight"* ]]
  [ "$(state mutation:preflight)" = open ]
  waitjob watch-mutation-preflight
  # The install ran though its package.json hadn't changed.
  grep -q -- "install --prefix $I/deps/js " "$NPMLOG"
  [ "$(cat "$CALLS")" = "preflight $R" ]
  run wch
  [ "$output" = "watch: mutation:preflight repaired" ]
  [ "$(state mutation:preflight)" = repaired ]
  [ ! -e "$F/blocks.tsv" ]
  run wch
  [ -z "$output" ]
  [ "$(grep -c . "$CALLS")" -eq 1 ]
}

@test "preflight: a repair that leaves it failing raises one measure-fault block with what was tried, and its retry runs the repair again" {
  js_harness
  pf_fail "Error [ERR_MODULE_NOT_FOUND]: Cannot find package 'fast-check'" "Cannot find package fast-check"
  wch > /dev/null
  waitjob watch-mutation-preflight
  run wch
  [ "$output" = "raised b1 measure-fault" ]
  [ "$(state mutation:preflight)" = blocked ]
  [[ "$(blk mutation:preflight)" == "open"$'\t'"retry,skip"$'\t'"The per-merge mutation preflight failed, so the watch reinstalled the harness's JS packages into the mutation copy and reran mutinc.sh's preflight, and it still fails: 1 of 1 merged tests"* ]]
  grep -qF "watch.py repair $R mutation:preflight" "$F/logs/blocks/b1.retry"
  grep -qP '\tmutation:preflight\tpreflight\tThe per-merge mutation preflight failed, so the watch reinstalled' "$F/logs/watch/faults.tsv"
  run wch
  [ -z "$output" ]
  # The block's retry starts the repair again, and a pass clears the block.
  touch "$PASS"
  run python3 "$WP" repair "$R" mutation:preflight
  [ "$status" -eq 0 ]
  [ "$output" = "watch: mutation:preflight repair started as job watch-mutation-preflight" ]
  waitjob watch-mutation-preflight
  run wch
  [[ $output == *"watch: mutation:preflight repaired"* ]]
  [[ $output == *"cleared b1"* ]]
  [ "$(grep -c '^preflight ' "$CALLS")" -eq 2 ]
  [ "$(grep -c . "$NPMLOG")" -eq 2 ]
}

@test "preflight: a failure no script repairs blocks at once and starts no job, and its retry reruns mutinc.sh preflight" {
  pf_fail "AssertionError: expected 2, got 3" "AssertionError: expected 2"
  run wch
  [[ $output == *"raised b1 measure-fault"* ]]
  [[ "$(blk mutation:preflight)" == *"The per-merge mutation preflight failed, and no script repairs it, so the watch tried nothing: 1 of 1 merged tests"* ]]
  [ ! -e "$CALLS" ]
  [ ! -e "$J/watch-mutation-preflight.cmd" ]
  touch "$PASS"
  python3 "$WP" repair "$R" mutation:preflight > /dev/null
  waitjob watch-mutation-preflight
  [ ! -e "$NPMLOG" ]
  run wch
  [[ $output == *"cleared b1"* ]]
  [ "$(state mutation:preflight)" = repaired ]
}

@test "missed: a merged test the latest preflight left out, though it landed before that preflight, gets mutinc.sh preflight once" {
  touch "$I/tool.env"
  AT=120 merge_bead framer-unit-a 'harness/unit/test_a.py=def test_a():\n    assert 1'
  mkdir -p "$I/preflight/$(( $(date +%s) - 60 ))-1"
  : > "$I/preflight/$(( $(date +%s) - 60 ))-1/tests.tsv"
  # A test merged after that preflight is the next job's, not a fault.
  merge_bead framer-unit-b 'harness/unit/test_b.py=def test_b():\n    assert 1'
  touch "$PASS"
  run wch
  [[ $output == *"watch: mutation:missed open: The latest per-merge mutation preflight left out 1 merged test: harness/unit/test_a.py::test_a"* ]]
  [[ $output != *test_b* ]]
  waitjob watch-mutation-missed
  [ "$(cat "$CALLS")" = "preflight $R" ]
  run wch
  [ "$output" = "watch: mutation:missed repaired" ]
}

@test "stale: a merge mutinc.sh hasn't processed after FRAMER_WATCH_STALE_MIN gets mutinc.sh merge once, and a fresh merge or a held lock doesn't" {
  AT=900 merge_bead framer-unit-a 'harness/unit/test_a.py=def test_a():\n    assert 1'
  FRAMER_WATCH_STALE_MIN=20 run wch
  [ -z "$output" ]
  # A job holds inc/lock, so the merge is in hand.
  exec 9>> "$I/lock"
  flock 9
  run wch
  exec 9>&-
  [ -z "$output" ]
  run wch
  [[ $output == *"watch: mutation:stale open: The per-merge mutation run hasn't processed 1 merge: framer-unit-a merged 15 min ago"* ]]
  waitjob watch-mutation-stale
  [ "$(cat "$CALLS")" = "merge $R" ]
  run wch
  [ "$output" = "watch: mutation:stale repaired" ]
}

@test "sut: a merge that left files under sut/ files one rework bead naming them and harness/<layer>/, stays open with no block, and the fix's merge repairs it" {
  merge_bead framer-component-parse 'harness/component/run=#!/usr/bin/env bash' 'sut/test/parse.test.js=test' 'sut/lib/a.py=x = 2'
  # A commit on main that no bead merged isn't a bead's fault.
  echo 'notes' > sut/NOTES.md && git add sut/NOTES.md && git commit -qm notes
  run wch
  [[ $output == *"watch: harness:sut:framer-component-parse open: framer-component-parse merged 2 paths under sut/ outside SUT_TEST_PATHS: sut/lib/a.py, sut/test/parse.test.js"* ]]
  [[ $output != *NOTES* ]]
  waitjob watch-harness-sut-framer-component-parse
  jq -e '.nodes[0].id == "framer-component-parse-fix" and .nodes[0].labels == ["test"] and .nodes[0].title == "Fix: Parse round trip"' "$F/beads/framer-component-parse-fix.json"
  jq -e '.nodes[0].description | contains("Fix after merge of framer-component-parse: its files landed under sut/ (sut/lib/a.py, sut/test/parse.test.js), and they belong under harness/component/")' "$F/beads/framer-component-parse-fix.json"
  jq -e '.edges == [{"from_key": "fix", "to_id": "framer-run", "type": "parent-child"}, {"from_key": "fix", "to_id": "framer-component-parse", "type": "discovered-from"}]' "$F/beads/framer-component-parse-fix.json"
  grep -qF "bd create --graph $F/beads/framer-component-parse-fix.json" "$BDLOG"
  grep -qF 'bd update framer-component-parse-fix --set-metadata rework_of=framer-component-parse' "$BDLOG"
  grep -qF 'bd update framer-component-parse --append-notes [claude] rework after merge: its files landed under sut/' "$BDLOG"
  run wch
  [ "$output" = "watch: harness:sut:framer-component-parse waits for framer-component-parse-fix to merge" ]
  [ "$(state harness:sut:framer-component-parse)" = open ]
  [ ! -e "$F/blocks.tsv" ]
  run wch
  [ -z "$output" ]
  [ "$(grep -c '^bd create' "$BDLOG")" -eq 1 ]
  # The fix moves the test and puts sut/ back as it was.
  git checkout -q -b bead/framer-component-parse-fix
  git rm -q sut/test/parse.test.js
  git checkout -q sut-import -- sut/lib/a.py
  printf 'import { test } from "node:test";\ntest("parses", () => {});\n' > harness/component/parse.test.js
  git add -A && git commit -qm fix
  git checkout -q main
  git merge -q --no-ff -m "Merge framer-component-parse-fix: fix" bead/framer-component-parse-fix
  run wch
  [ "$output" = "watch: harness:sut:framer-component-parse repaired" ]
}

@test "sut: a path under run.env's SUT_TEST_PATHS is no fault" {
  echo "SUT_TEST_PATHS='sut/test/'" >> "$F/run.env"
  merge_bead framer-unit-spec 'sut/test/ParseSpec.scala=class ParseSpec'
  run wch
  [ -z "$output" ]
  SUT_TEST_PATHS='' run wch
  [[ $output == *"watch: harness:sut:framer-unit-spec open: "* ]]
}

@test "coverage bounds: line numbers that can't all hold block at once with the three numbers, and a combined.tsv back above before clears it" {
  printf 'sut/lib/a.py\t10\t20\t11-20\n' > "$F/gain/before.tsv"
  printf 'sut/lib/a.py\t6\t20\t7-20\n' > "$F/gain/harness.tsv"
  printf '# path\tcovered\tstatements\tmissing\nsut/lib/a.py\t8\t20\t9-20\n' > "$F/gain/combined.tsv"
  run wch
  [[ $output == *"raised b1 measure-fault"* ]]
  [[ "$(blk coverage:bounds:lines)" == *"Line coverage's three numbers can't all hold, and no script repairs it, so the watch tried nothing: before 10 of 20, harness alone 6 of 20, after 8 of 20. After is less than before"* ]]
  [ "$(state coverage:bounds:lines)" = blocked ]
  printf 'sut/lib/a.py\t12\t20\t13-20\n' > "$F/gain/combined.tsv"
  run wch
  [[ $output == *"watch: coverage:bounds:lines cleared"* ]]
  [[ $output == *"cleared b1"* ]]
}

# testFramer-6w8.29: smoke run cc-smoke-3's gain.md read branches 380
# before, 688 harness alone and 1081 after, of 1084, and the watch said
# nothing. Node's lcov ids had joined unrelated branches.
@test "coverage bounds: branch numbers that can't all hold block with the three numbers, facts carry the why, and before-branches.tsv on one set clears it" {
  printf 'sut/lib/a.js\t9\t10\t4\t3\t4\t5.2.0\n' > "$F/gain/before.tsv"
  printf 'sut/lib/a.js\t8\t10\t3-4\t6\t10\t2.3.0,3.5.0,7.8.0,9.9.0\n' > "$F/gain/harness.tsv"
  why='before 3 of 4, harness alone 6 of 10, after 10 of 10. The runs count different branches in 1 of the 1 files they share, as in `sut/lib/a.js`. After is more than before plus harness alone, 9'
  run wch
  [[ $output == *"watch: coverage:bounds:branches open: Branch coverage's three numbers can't all hold: $why"* ]]
  [[ $output == *"raised b1 measure-fault"* ]]
  [ "$(state coverage:bounds:branches)" = blocked ]
  [ -z "$(state coverage:bounds:lines)" ]
  [[ "$(blk coverage:bounds:branches)" == *"so the watch tried nothing: $why"* ]]
  # gain.md gives the why once, as not measured, and lists no fault for it.
  bash "$SK/gain.sh" "$F" > "$F/gain.md"
  [ "$(grep -c 'before 3 of 4' "$F/gain.md")" -eq 1 ]
  ! grep -qF 'Measure fault `coverage:bounds' "$F/gain.md"
  python3 "$SK/facts.py" "$R" --print > "$D/facts.json"
  python3 - "$D/facts.json" "$why" <<'EOF'
import json, sys
f, why = json.load(open(sys.argv[1])), sys.argv[2]
a = f["gain.branches.after"]
assert a["value"] is None and a["why"].endswith(": " + why) and a["fault"] == ["coverage:bounds:branches"], a
assert f["gain.lines.after"]["value"] == 9 and "fault" not in f["gain.lines.after"], f["gain.lines.after"]
EOF
  printf 'sut/lib/a.js\t9\t10\t4\t7\t10\t2.3.0,9.9.0,9.9.1\n' > "$F/gain/before-branches.tsv"
  run wch
  [[ $output == *"watch: coverage:bounds:branches cleared"* ]]
}

@test "dead job: a dead mutinc-wrap starts again once, a second death blocks, and health raises no dead-job block of its own" {
  printf '%s\n' sleep 30 > "$J/mutinc-wrap.cmd"
  bash -c 'echo $$' > "$J/mutinc-wrap.pid"
  run wch
  [[ $output == *"watch: mutation:job:mutinc-wrap open: The background job mutinc-wrap stopped with no result"* ]]
  [[ $output == *"watch: mutation:job:mutinc-wrap repair started as job mutinc-wrap"* ]]
  pid=$(cat "$J/mutinc-wrap.pid")
  kill -0 "$pid"
  run wch
  [ -z "$output" ]
  # It dies again with no exit code.
  kill -9 -- "-$pid"
  for _ in $(seq 50); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  run wch
  [ "$output" = "raised b1 measure-fault" ]
  [[ "$(blk mutation:job:mutinc-wrap)" == *"The background job mutinc-wrap stopped with no result, so the watch started job mutinc-wrap again, and it stopped again with no result" ]]
  run python3 "$SK/health.py" check "$R"
  [[ $output != *dead-job* ]]
  ! grep -q 'dead-job' "$F/blocks.tsv" || false
  # The page's retry starts it once more, and an exit code repairs it.
  printf '%s\n' true > "$J/mutinc-wrap.cmd"
  python3 "$WP" repair "$R" mutation:job:mutinc-wrap > /dev/null
  waitjob mutinc-wrap
  run wch
  [[ $output == *"watch: mutation:job:mutinc-wrap repaired"* ]]
  [[ $output == *"cleared b1"* ]]
}

# testFramer-6w8.27: in smoke run cc-smoke-2 trace.py's rule named no
# *-test.js file a test. The per-merge covers, the preflight and the trace
# saw 0 of 36 tests, gain.md read harness alone 0 of 2006, and mutinc-wrap
# exited 0 after 4 s having run no mutant. Nothing flagged any of it.
@test "untraced: a merged bead whose test-named files the trace doesn't list blocks at once, and a merge that puts them where it looks clears it" {
  merge_bead framer-component-po 'harness/component/po_tests.js=import { test } from "node:test";\ntest("po parses", () => {});' 'harness/component/run=#!/usr/bin/env bash'
  run wch
  [[ $output == *"watch: harness:untraced open: The trace lists no test in the test files of 1 merged bead, so per-test coverage and the mutation preflight miss them: framer-component-po (harness/component/po_tests.js)"* ]]
  [[ $output == *"raised b1 measure-fault"* ]]
  [ "$(state harness:untraced)" = blocked ]
  [[ "$(blk harness:untraced)" == *"miss them, and no script repairs it, so the watch tried nothing: framer-component-po (harness/component/po_tests.js)" ]]
  [ ! -e "$J/watch-harness-untraced.cmd" ]
  # A merge that moves the test under a name the trace reads clears it.
  git checkout -q -b bead/framer-component-po-fix main
  git mv harness/component/po_tests.js harness/component/po-test.js
  git commit -qm fix
  git checkout -q main
  git merge -q --no-ff -m "Merge framer-component-po-fix: fix" bead/framer-component-po-fix
  run wch
  [[ $output == *"watch: harness:untraced cleared"* ]]
  [[ $output == *"cleared b1"* ]]
}

@test "harness alone: no covered line with a bead merge that changed harness/ blocks at once with why, a covered row clears it, and with no merge it's no fault" {
  : > "$F/gain/harness.tsv"
  run wch
  [ -z "$output" ]
  merge_bead framer-unit-a 'harness/unit/test_a.py=def test_a():\n    assert 1'
  : > "$F/gain/harness.missing"
  run wch
  [[ $output == *"watch: coverage:harness-alone open: Harness-alone coverage reads 0 lines with 1 bead merge on main that changed harness/: gain/harness.tsv covers no line, and logs/trace/covers-tests.tsv lists no harness test"* ]]
  [ "$(state coverage:harness-alone)" = blocked ]
  printf 'harness/unit/test_a.py::test_a\n' > "$F/gain/harness.missing"
  printf 'sut/lib/a.py\t0\t1\t1\n' > "$F/gain/harness.tsv"
  run wch
  [[ "$(blk coverage:harness-alone)" == *"gain/harness.tsv covers no line, and 1 harness test has no cover report (gain/harness.missing): harness/unit/test_a.py::test_a" ]]
  printf 'sut/lib/a.py\t1\t1\t\n' > "$F/gain/harness.tsv"
  run wch
  [[ $output == *"watch: coverage:harness-alone cleared"* ]]
}

# wrap_began: wrap's park step, a minute ago, with a cover-run and the inc
# copy set up.
wrap_began() {
  echo "$(date +%s) T+72" > "$F/logs/wrap.started"
  touch -d '-60 seconds' "$F/logs/wrap.started"
  touch "$I/tool.env"
  echo 'node --test' > "$F/cover-run"
}

@test "wrap: a mutinc-wrap that exits 0 with no fresh mutants-harness.tsv is a fault naming its log line, and its retry starts the job again" {
  wrap_began
  printf 'mutinc: the inc copy isn'"'"'t set up or the before phase isn'"'"'t done, so 554 mutants wait\nmutinc: 18 merges processed, 0 of 1850 after-queue mutants run\nmutinc: wrap took 4s\n' > "$J/mutinc-wrap.log"
  printf '%s\n' bash -c 'touch "$0/gain/mutants-harness.tsv" "$0/logs/mutation/inc/wrap.done"' "$F" > "$J/mutinc-wrap.cmd"
  touch -d '-50 seconds' "$J/mutinc-wrap.cmd"
  echo 0 > "$J/mutinc-wrap.rc"
  touch "$I/wrap.done"
  # trace-wrap wrote its harness.tsv, so it's no fault, whatever its exit.
  printf 'harness trace\n' > "$J/trace-wrap.cmd"
  touch -d '-40 seconds' "$J/trace-wrap.cmd"
  echo 1 > "$J/trace-wrap.rc"
  printf 'sut/lib/a.py\t1\t1\t\n' > "$F/gain/harness.tsv"
  run wch
  [[ $output == *"watch: mutation:wrap:mutinc-wrap open: Wrap's measure job mutinc-wrap ended without its result: exit 0, gain/mutants-harness.tsv not written since it started. Its log: mutinc: the inc copy isn't set up or the before phase isn't done, so 554 mutants wait"* ]]
  [[ $output == *"raised b1 measure-fault"* ]]
  [[ $output != *coverage:wrap* ]]
  grep -qF "watch.py repair $R mutation:wrap:mutinc-wrap" "$F/logs/blocks/b1.retry"
  # A preflight failure names the cause, so it alone stays.
  pf_fail "AssertionError: expected 2" "AssertionError: expected 2"
  run wch
  [[ $output == *"watch: mutation:wrap:mutinc-wrap cleared"* ]]
  rm "$I/broken"
  wch > /dev/null
  run python3 "$WP" repair "$R" mutation:wrap:mutinc-wrap
  [ "$output" = "watch: mutation:wrap:mutinc-wrap repair started as job mutinc-wrap" ]
  waitjob mutinc-wrap
  run wch
  [[ $output == *"watch: mutation:wrap:mutinc-wrap repaired"* ]]
}

@test "wrap: a measure job that never ran is a fault once trace-wrap starts, or once the gain step runs check --wrap, and not before wrap" {
  touch "$I/tool.env"
  printf 'harness trace\n' > "$J/trace-wrap.cmd"
  run wch
  [ -z "$output" ]
  wrap_began
  run wch
  [[ $output == *"watch: mutation:wrap:mutinc-wrap open: Wrap's measure job mutinc-wrap never ran: logs/jobs/mutinc-wrap.cmd is missing"* ]]
  [[ $output != *coverage:wrap* ]]
  rm "$J/trace-wrap.cmd"
  run wch
  [[ $output == *"watch: mutation:wrap:mutinc-wrap cleared"* ]]
  run fr watch check --wrap
  [[ $output == *"watch: coverage:wrap:trace-wrap open: Wrap's measure job trace-wrap never ran: logs/jobs/trace-wrap.cmd is missing"* ]]
  # The gain step's mark holds for later checks.
  run wch
  [[ $output != *"cleared"* ]]
  [ "$(state coverage:wrap:trace-wrap)" = blocked ]
  run fr watch check --oops
  [ "$status" -ne 0 ]
}

# testFramer-2fw.7: once recon proved a verb, callers run it, so a cover-run
# or kill-apply written after INDEX.md is a script someone wrote for its job.
@test "verb shadow: a cover-run or kill-apply newer than INDEX.md while its verb is present blocks at once, and an older file or a missing verb is no fault" {
  local d=$F/scripts VS="$SK/../framer-verbs/verbs.sh"
  bash "$VS" new cover-test "$d" > /dev/null
  bash "$VS" manifest cover-test "$d" status=present tool=node
  bash "$VS" missing apply-mutant "$d" "no mutation tool" > /dev/null
  bash "$VS" index "$d" > /dev/null
  touch -d '-60 seconds' "$d/INDEX.md"
  # Recon's cover-run from before the verbs, and a kill-apply with no verb.
  echo 'node --test' > "$F/cover-run"
  touch -d '-120 seconds' "$F/cover-run"
  echo 'python3 apply.py' > "$F/kill-apply"
  run wch
  [ -z "$output" ]
  echo 'c8 node --test' > "$F/cover-run"
  run wch
  [[ $output == *"watch: verbs:shadow:cover-run open: A run-written .framer/cover-run shadows the proved verb cover-test: .framer/cover-run changed after .framer/scripts/INDEX.md. Callers run .framer/scripts/cover-test, so remove the file, or raise a block naming what cover-test can't do"* ]]
  [[ $output == *"raised b1 measure-fault"* ]]
  [[ $output != *kill-apply* ]]
  [ "$(state verbs:shadow:cover-run)" = blocked ]
  [[ "$(blk verbs:shadow:cover-run)" == *"shadows the proved verb cover-test, and no script repairs it, so the watch tried nothing: "* ]]
  [ ! -e "$J/watch-verbs-shadow-cover-run.cmd" ]
  run python3 "$WP" repair "$R" verbs:shadow:cover-run
  [[ $output == *"has no repair to run"* ]]
  rm "$F/cover-run"
  run wch
  [[ $output == *"watch: verbs:shadow:cover-run cleared"* ]]
  [[ $output == *"cleared b1"* ]]
  # apply-mutant proved later: the kill-apply written since is a fault too.
  bash "$VS" new apply-mutant "$d" > /dev/null
  bash "$VS" manifest apply-mutant "$d" status=present tool=stryker
  bash "$VS" index "$d" > /dev/null
  touch -d '-60 seconds' "$d/INDEX.md"
  run wch
  [[ $output == *"watch: verbs:shadow:kill-apply open: A run-written .framer/kill-apply shadows the proved verb apply-mutant"* ]]
}

@test "repair-all: at wrap each open fault's fix runs once in line, and its measure is left to wrap's runs" {
  run python3 "$WP" repair-all "$R"
  [ "$status" -eq 0 ]
  [ "$output" = "watch: no fault open" ]
  js_harness
  pf_fail "Error [ERR_MODULE_NOT_FOUND]: Cannot find package 'fast-check'" "Cannot find package fast-check"
  touch "$I/preflight.ok"
  run fr watch repair-all
  [ "$status" -eq 0 ]
  [ "$output" = "watch: mutation:preflight: reinstalled the harness's JS packages into the mutation copy. Wrap's mutation run reruns the preflight" ]
  grep -q -- "install --prefix $I/deps/js " "$NPMLOG"
  [ ! -e "$CALLS" ]
  [ ! -e "$I/preflight.ok" ]
  [ "$(state mutation:preflight)" = open ]
}

@test "health: runs the watch when main moved or a watched file changed, and not on a quiet pass" {
  runs() { jq -r .runs "$F/logs/watch/last.json"; }
  python3 "$SK/health.py" check "$R"
  [ "$(runs)" -eq 1 ]
  python3 "$SK/health.py" check "$R"
  [ "$(runs)" -eq 1 ]
  merge_bead framer-unit-a 'harness/unit/test_a.py=def test_a():\n    assert 1'
  python3 "$SK/health.py" check "$R"
  [ "$(runs)" -eq 2 ]
  pf_fail "AssertionError: expected 2" "AssertionError: expected 2"
  run python3 "$SK/health.py" check "$R"
  [ "$(runs)" -eq 3 ]
  [[ $output == *"raised b1 measure-fault"* ]]
  # A fault open runs it again after FRAMER_WATCH_EVERY seconds.
  FRAMER_WATCH_EVERY=0 python3 "$SK/health.py" check "$R"
  [ "$(runs)" -eq 4 ]
}
