#!/usr/bin/env bats
# mutinc.sh reruns the mutation after-run and the trace after each merge, in
# the background, so wrap only totals up (testFramer-own.149). Run 8's wrap
# spent 19 of 26 minutes on that work after the build stopped.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  MI="$BATS_TEST_DIRNAME/mutinc.sh"
  D="$BATS_TEST_TMPDIR"
  R="$D/root"
  F="$R/.framer" L="$R/.framer/logs/mutation" I="$R/.framer/logs/mutation/inc"
  git init -q -b main "$R"
  mkdir -p "$R/sut/pkg" "$R/harness/unit" "$F/gain" "$F/recon" "$L/before" "$I/work"
  printf '.framer/\nresults/\n__pycache__/\n' > "$R/.gitignore"
  printf 'def a():\n    return 1\n' > "$R/sut/pkg/a.py"
  printf 'def b():\n    return 2\n' > "$R/sut/pkg/b.py"
  # A harness whose JUnit lists every test function it holds.
  cat > "$R/harness/run" <<'SH'
#!/usr/bin/env bash
H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$H/results"
{ echo "<testsuite>"; grep -rhoE 'def test_[a-z0-9_]+' "$H" --include='*.py' | sed 's/def //' | sort -u |
  while read -r t; do echo "<testcase classname=\"harness.unit\" name=\"$t\"/>"; done; echo "</testsuite>"; } > "$H/results/unit.xml"
SH
  chmod +x "$R/harness/run"
  git -C "$R" add -A && git -C "$R" commit -qm base
  printf 'BUILD_START=%s\nTRACE_RERUNS=1\n' "$(( $(date +%s) - 600 ))" > "$F/run.env"
  # Recon's before phase: 4 mutants, 2 a file, all survivors of the SUT's tests.
  printf 'a_1\na_2\nb_1\nb_2\n' > "$L/before/ran.txt"
  printf 'a_1\tsut/pkg/a.py\t2\treturn\t1 -> 2\na_2\tsut/pkg/a.py\t2\treturn\t1 -> None\nb_1\tsut/pkg/b.py\t2\treturn\t2 -> 3\nb_2\tsut/pkg/b.py\t2\treturn\t2 -> None\n' > "$L/catalog.tsv"
  printf 'a_1\tsut/pkg/a.py\t2\tsurvived\t1 -> 2\treturn\na_2\tsut/pkg/a.py\t2\tsurvived\t1 -> None\treturn\nb_1\tsut/pkg/b.py\t2\tsurvived\t2 -> 3\treturn\nb_2\tsut/pkg/b.py\t2\tsurvived\t2 -> None\treturn\n' > "$F/gain/mutants-before.tsv"
  printf 'STATUS: done\n' > "$F/recon/mutation.md"
  # A fake tool: kills a mutant when the copy's harness holds its killer.
  printf 'a_1 test_a1\na_2 test_a2\nb_1 test_b1\n' > "$D/killers"
  cat > "$D/fakemut" <<'SH'
#!/usr/bin/env bash
echo "$*" >> "$FAKE_CALLS"
[[ -z ${FAKE_MUTSLEEP:-} ]] || sleep "$FAKE_MUTSLEEP"
for id in "$@"; do
  k=$(awk -v id="$id" '$1 == id { print $2 }' "$FAKE_KILLERS")
  st=survived
  [[ -n $k ]] && grep -rq "def $k" harness/ 2>/dev/null && st=killed
  touch results.txt; grep -v "^    $id: " results.txt > results.tmp; mv results.tmp results.txt
  echo "    $id: $st" >> results.txt
done
SH
  chmod +x "$D/fakemut"
  export FAKE_CALLS="$D/calls" FAKE_KILLERS="$D/killers"
  # The per-test cover command: test_a* reaches a.py, test_b* reaches b.py.
  cat > "$F/cover-run" <<'SH'
f=sut/pkg/a.py; case $TEST_NAME in test_b*) f=sut/pkg/b.py ;; esac; printf '{"files": {"%s/%s": {"executed_lines": [1, 2]}}}' "$ROOT" "$f" > "$OUT"
SH
}

tool_env() {
  printf 'INC_CMD=%q\nINC_RESULTS=%q\nINC_ABORT=\nINC_ENV=\n' "bash $D/fakemut" "cat results.txt" > "$I/tool.env"
  pre_env
}

# pre_env: a preflight that writes JUnit for every test function in the
# copy's harness. A file importing a module python can't find doesn't
# collect, and a test named in $FAKE_PREFAIL fails (testFramer-own.204).
pre_env() {
  cat > "$D/fakepre" <<'SH'
#!/usr/bin/env bash
echo "${MUTANT_UNDER_TEST:-unset}" >> "$FAKE_PRECALLS"
[[ -z ${FAKE_PRESLEEP:-} ]] || sleep "$FAKE_PRESLEEP"
{ echo '<testsuite>'
  find harness -name 'test_*.py' | sort | while read -r f; do
    m=$(sed -n 's/^import \([a-z_]*\)$/\1/p' "$f" | head -n 1)
    if [[ -n $m ]] && ! python3 -c "import $m" 2>/dev/null; then echo "ERROR collecting $f" >&2; continue; fi
    cl=$(echo "${f%.py}" | tr / .)
    grep -oE 'def test_[a-z0-9_]+' "$f" | sed 's/def //' | while read -r t; do
      if [[ ,${FAKE_PREFAIL:-}, == *",$t,"* ]]; then echo "<testcase classname=\"$cl\" name=\"$t\"><failure message=\"TemplateNotFound: page.html\"/></testcase>"
      else echo "<testcase classname=\"$cl\" name=\"$t\"/>"; fi
    done
  done
  echo '</testsuite>'; } > "$JUNIT"
SH
  chmod +x "$D/fakepre"
  export FAKE_PRECALLS="$D/precalls"
  printf 'INC_PREFLIGHT=%q\n' "MUTANT_UNDER_TEST=framer_preflight bash $D/fakepre" >> "$I/tool.env"
}

# merge_bead <bead> <file> <test> ...: a bead branch adding a test file, merged as the gate does.
merge_bead() {
  local bead=$1 file=$2 t
  shift 2
  git -C "$R" checkout -qb "bead/$bead"
  for t in "$@"; do
    printf 'def %s():\n    """Driver: stake 1\n    Proves: it\n    Oracle: doc-1\n    Kind: spec\n    """\n    assert True\n\n\n' "$t" >> "$R/$file"
  done
  git -C "$R" add -A && git -C "$R" commit -qm "$bead"
  git -C "$R" checkout -q main
  git -C "$R" merge -q --no-ff -m "Merge $bead: tests for $bead" "bead/$bead"
}

@test "merge: before the inc copy is set up, a merge's tests get coverage and reruns, and its mutants wait" {
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"isn't set up"* ]]
  grep -qP '^1\t[0-9a-f]{40}\tframer-unit-a\t[0-9]+\tsut/pkg/a.py\t' "$I/merges.tsv"
  [ ! -e "$D/calls" ]
  grep -qP '^harness.unit\ttest_a1\t1\t1\t0$' "$I/reruns/reruns.tsv"
  [ "$(cat "$I/reruns/reruns.tree")" = "$(git -C "$R" rev-parse main:harness)" ]
  [ "$(bash "$MI" due "$R" | paste -sd' ')" = "a_1 a_2" ]
}

@test "merge: runs only the live mutants of files the merged tests reach, and logs each kill under the merge" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [ "$(cat "$D/calls")" = "a_1 a_2" ]
  H="$F/gain/mutants-harness.tsv"
  grep -qP '^a_1\tsut/pkg/a.py\t2\tkilled\t' "$H"
  grep -qP '^a_2\tsut/pkg/a.py\t2\tsurvived\t' "$H"
  # No merged test reached b.py, so its mutants read not-reached, unrun.
  grep -qP '^b_1\tsut/pkg/b.py\t2\tnot-reached\t' "$H"
  [ "$(grep -c '^b_' "$I/state.tsv")" -eq 0 ]
  # After keeps before's rows for the mutants not rerun yet, as union does.
  grep -qP '^b_1\tsut/pkg/b.py\t2\tsurvived\t' "$F/gain/mutants-after.tsv"
  grep -qP '^a_1\tsut/pkg/a.py\t2\tkilled\t' "$F/gain/mutants-after.tsv"
  [ -f "$F/gain/survivors-after.tsv" ]
  grep -qP '^a_1\tsut/pkg/a.py\tframer-unit-a\t-\t[0-9]+\tkilled$' "$F/gain/survivor-kills.tsv"
  ! grep -q '^a_2' "$F/gain/survivor-kills.tsv"
}

@test "merge: a later merge reruns its file's survivors, never a killed mutant, and an unreached file waits" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  bash "$MI" merge "$R" >/dev/null
  merge_bead framer-unit-a2 harness/unit/test_a2.py test_a2
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [ "$(sed -n 2p "$D/calls")" = "a_2" ]
  grep -qP '^a_2\tsut/pkg/a.py\tframer-unit-a2\t-\t[0-9]+\tkilled$' "$F/gain/survivor-kills.tsv"
  merge_bead framer-unit-b harness/unit/test_b.py test_b1
  bash "$MI" merge "$R" >/dev/null
  [ "$(sed -n 3p "$D/calls")" = "b_1 b_2" ]
  [ "$(wc -l < "$D/calls")" -eq 3 ]
}

@test "merge: merges that land together run once, at main's tip" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  merge_bead framer-unit-b harness/unit/test_b.py test_b1
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [ "$(cat "$D/calls")" = "a_1 a_2 b_1 b_2" ]
  [ "$(cut -f3 "$I/merges.tsv" | paste -sd' ')" = "framer-unit-a framer-unit-b" ]
  grep -qP '^b_1\tsut/pkg/b.py\tframer-unit-b\t' "$F/gain/survivor-kills.tsv"
  # The next job finds nothing new and runs nothing.
  run bash "$MI" merge "$R"
  [[ $output == *"no new merge on main"* ]]
  [ "$(wc -l < "$D/calls")" -eq 1 ]
}

@test "merge: with no per-test cover command, every file counts as reached" {
  tool_env
  rm "$F/cover-run"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  grep -qP '^1\t[0-9a-f]{40}\tframer-unit-a\t[0-9]+\t\*\t' "$I/merges.tsv"
  [ "$(cat "$D/calls")" = "a_1 a_2 b_1 b_2" ]
}

@test "merge: a merge that adds no test reaches nothing, and runs no mutant" {
  tool_env
  git -C "$R" checkout -qb bead/framer-cap-x
  mkdir -p "$R/harness/support/x" && echo 'export X=1' > "$R/harness/support/x/env.sh"
  git -C "$R" add -A && git -C "$R" commit -qm cap && git -C "$R" checkout -q main
  git -C "$R" merge -q --no-ff -m "Merge framer-cap-x: Capability: x" bead/framer-cap-x
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  grep -qP '^1\t[0-9a-f]{40}\tframer-cap-x\t[0-9]+\t-\t' "$I/merges.tsv"
  [ ! -e "$D/calls" ]
}

@test "wrap: runs the mutants no merge reached and nothing still current, matching one full run on the final harness" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  bash "$MI" merge "$R" >/dev/null
  merge_bead framer-unit-a2 harness/unit/test_a2.py test_a2
  bash "$MI" merge "$R" >/dev/null
  run bash "$MI" wrap "$R" --budget 2
  [ "$status" -eq 0 ]
  [ "$(sed -n 3p "$D/calls")" = "b_1 b_2" ]
  [[ $output == *"4 of 4 after-queue mutants run, 2 killed, 0 due now, 0 due at wrap"* ]]
  [[ $output == *"wrap took"* ]]
  # One full after-run over every id on the final harness gives the same rows.
  mkdir -p "$D/full" && cp -a "$R/harness" "$D/full/harness"
  (cd "$D/full" && FAKE_CALLS="$D/full-calls" bash "$D/fakemut" a_1 a_2 b_1 b_2)
  diff <(cut -f1,4 "$F/gain/mutants-harness.tsv") <(sed 's/^ *//; s/: /\t/' "$D/full/results.txt")
}

@test "wrap: with the inc copy never set up, exits 3 so wrap runs PHASE after" {
  run bash "$MI" wrap "$R"
  [ "$status" -eq 3 ]
  [[ $output == *"Run PHASE after"* ]]
}

# testFramer-6w8.27: smoke run cc-smoke-2's StrykerJS lane wrote
# mutants-before.tsv and no catalog.tsv. Every merge job and wrap said "the
# inc copy isn't set up or the before phase isn't done", wrap exited 0 and
# gain.md read "After: not run".
@test "wrap: a done before phase with no catalog.tsv gets one from mutants-before.tsv, and the merges and wrap run their mutants" {
  tool_env
  rm "$L/catalog.tsv"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [[ $output != *"isn't"* ]]
  [ "$(cat "$D/calls")" = "a_1 a_2" ]
  [ "$(cat "$L/catalog.tsv")" = "$(printf 'a_1\tsut/pkg/a.py\t2\treturn\t1 -> 2\na_2\tsut/pkg/a.py\t2\treturn\t1 -> None\nb_1\tsut/pkg/b.py\t2\treturn\t2 -> 3\nb_2\tsut/pkg/b.py\t2\treturn\t2 -> None')" ]
  grep -q 'catalog: wrote logs/mutation/catalog.tsv from gain/mutants-before.tsv, 4 mutants' "$I/job.log"
  run bash "$MI" wrap "$R" --budget 1
  [ "$status" -eq 0 ]
  [[ $output == *"4 of 4 after-queue mutants run, 1 killed"* ]]
  grep -qP '^a_1\tsut/pkg/a.py\t2\tkilled\t1 -> 2\treturn' "$F/gain/mutants-harness.tsv"
}

@test "wrap: with the copy set up and the before phase not done, wrap fails, names what it lacks, and gain.md gives no after score" {
  tool_env
  printf 'STATUS: running\n' > "$F/recon/mutation.md"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"the before phase isn't done (recon/mutation.md isn't STATUS: done), so 4 mutants wait"* ]]
  printf 'sut/pkg/a.py\t2\t2\t\nsut/pkg/b.py\t2\t2\t\n' > "$F/gain/harness.tsv"
  printf 'STATUS: done\nRISK: sut/pkg/\n---\n' > "$F/recon/stakes.md"
  bash "$BATS_TEST_DIRNAME/../framer-run/gain.sh" "$F" > "$F/gain.md"
  run bash "$MI" wrap "$R" --budget 1
  [ "$status" -eq 1 ]
  [[ $output == *"FAILED: wrap's mutation run didn't finish: the before phase isn't done: recon/mutation.md isn't STATUS: done"* ]]
  [ ! -e "$I/wrap.done" ]
  [ ! -e "$D/calls" ]
  grep -q 'After: FAILED.*the before phase isn.t done: recon/mutation.md isn.t STATUS: done' "$F/gain.md"
}

@test "merge: each new kill is traced to its tests, and the trace stays current until a merge reaches its file" {
  tool_env
  # A harness that fails test_a1 while a.py holds MUTATED.
  cat > "$R/harness/run" <<'SH'
#!/usr/bin/env bash
H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$H/results"
{ echo "<testsuite>"; grep -rhoE 'def test_[a-z0-9_]+' "$H" --include='*.py' | sed 's/def //' | sort -u |
  while read -r t; do
    if [[ $t == test_a* ]] && grep -q MUTATED "$H/../sut/pkg/a.py"; then echo "<testcase classname=\"harness.unit\" name=\"$t\"><failure/></testcase>"
    else echo "<testcase classname=\"harness.unit\" name=\"$t\"/>"; fi
  done; echo "</testsuite>"; } > "$H/results/unit.xml"
SH
  git -C "$R" commit -qam "failing harness"
  echo 'echo MUTATED >> "$TREE/$MUTANT_FILE"' > "$F/kill-apply"
  echo 'true' > "$F/kill-restore"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  grep -qP '^a_1\tsut/pkg/a.py\tharness.unit\ttest_a1$' "$I/kills/kills.tsv"
  [ "$(cat "$I/kills/current.txt")" = a_1 ]
  merge_bead framer-unit-b harness/unit/test_b.py test_b1
  bash "$MI" merge "$R" >/dev/null
  # b.py's merge left a_1's trace current, and traced b_1.
  grep -qx a_1 "$I/kills/current.txt"
  grep -qx b_1 "$I/kills/kills-ran.txt"
  merge_bead framer-unit-a2 harness/unit/test_a2.py test_a2
  bash "$MI" merge "$R" >/dev/null
  # A merge that reached a.py traced a_1 again, and now names both killers.
  grep -qP '^a_1\tsut/pkg/a.py\tharness.unit\ttest_a2$' "$I/kills/kills.tsv"
  grep -qP '^a_1\tsut/pkg/a.py\tharness.unit\ttest_a1$' "$I/kills/kills.tsv"
  grep -qx a_1 "$I/kills/current.txt"
}

@test "merge: the job refreshes Explore's data, so per-merge kills show as they land" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  X="$F/viewer/explore/tree.json"
  [ -f "$X" ]
  c=$(jq -r '.project.groups[] | select(any(.files[]; .path == "sut/pkg/a.py")) | .chunk' "$X")
  [ "$(jq -r '.files[].mutants[] | select(.id == "a_1") | .outcome.harness' "$F/viewer/explore/$c")" = killed ]
}

@test "merge: a job waits for the one holding the lock, then finds its merge done" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  flock "$I/lock" sleep 2 &
  holder=$!
  sleep 0.5
  run bash "$MI" merge "$R"
  wait "$holder"
  [ "$status" -eq 0 ]
  [ "$(cat "$D/calls")" = "a_1 a_2" ]
}

@test "status: one line of counts" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  bash "$MI" merge "$R" >/dev/null
  run bash "$MI" status "$R"
  [ "$status" -eq 0 ]
  [ "$output" = "mutinc: 1 merges processed, 2 of 4 after-queue mutants run, 1 killed, 0 due now, 2 due at wrap" ]
}

@test "merge: a tool that runs none of the mutants marks the copy broken, and a run that works clears it" {
  printf 'INC_CMD=%q\nINC_RESULTS=%q\nINC_ABORT=%q\nINC_ENV=\n' "echo 'ERROR harness/e2e - Failed: pytest_plugins'; echo 'failed to collect stats'; exit 1" "true" "failed to collect stats" > "$I/tool.env"
  pre_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  grep -q 'mutation: the tool ran 0 of 2 and exited 1' "$I/broken"
  grep -q 'ERROR harness/e2e' "$I/broken"
  # The copy is fixed. The next job runs what the failed one left due, with no new merge.
  tool_env
  run bash "$MI" merge "$R"
  [ "$(cat "$D/calls")" = "a_1 a_2" ]
  [ ! -e "$I/broken" ]
}

@test "merge: a cover command that gives no report marks the copy broken and counts every file reached" {
  tool_env
  echo 'exit 1' > "$F/cover-run"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  grep -q "covers: cover-run gave no report for framer-unit-a's tests" "$I/broken"
  grep -qP '^1\t[0-9a-f]{40}\tframer-unit-a\t[0-9]+\t\*\t' "$I/merges.tsv"
}

@test "merge: with one job running and one waiting, a third exits at once and the waiter takes its merge" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  flock "$I/lock" sleep 3 &
  holder=$!
  sleep 0.5
  bash "$MI" merge "$R" > "$D/waiter.out" 2>&1 &
  waiter=$!
  sleep 0.5
  merge_bead framer-unit-b harness/unit/test_b.py test_b1
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"a job is already queued"* ]]
  wait "$holder" "$waiter"
  [ "$(cut -f3 "$I/merges.tsv" | paste -sd' ')" = "framer-unit-a framer-unit-b" ]
  [ "$(cat "$D/calls")" = "a_1 a_2 b_1 b_2" ]
}


# testFramer-own.161: run 9's unit runner put hypothesis in its own .deps,
# and mutmut's test listing in the inc copy failed on it from T+26 on. Each
# later job said "tool exit 0" and recorded its mutants as no-tests, and
# gain.md gave 793 killed after against 792 before, while the gate's kill
# checks had verified 31. A fake tool here fails to collect while a harness
# test imports fakedep and fakedep isn't on the path.
dep_tool() {
  cat > "$D/fakemut2" <<'SH'
#!/usr/bin/env bash
echo "$*" >> "$FAKE_CALLS"
echo "${FRAMER_DEVBOX_SEEN:-}" >> "$FAKE_CALLS.devbox"
if grep -rqs '^import fakedep' harness/ && ! python3 -c 'import fakedep' 2>/dev/null; then
  echo "E   ModuleNotFoundError: No module named 'fakedep'"
  echo "1 tests collected, 1 error in 0.12s"
  echo "Failed to collect list of tests"
  for id in "$@"; do echo "    $id: no tests" >> results.txt; done
  exit 1
fi
exec bash "$FAKE_DIR/fakemut" "$@"
SH
  chmod +x "$D/fakemut2"
  export FAKE_DIR="$D"
  printf 'INC_CMD=%q\nINC_RESULTS=%q\nINC_ABORT=\nINC_ENV=\n' "bash $D/fakemut2" "cat results.txt" > "$I/tool.env"
  pre_env
}

# merge_dep <bead>: a unit layer test that kills a_2 and imports fakedep,
# with fakedep in the layer's requirements file.
merge_dep() {
  git -C "$R" checkout -qb "bead/$1"
  printf 'fakedep==1.0\n' > "$R/harness/unit/requirements.txt"
  printf 'import fakedep\n\n\ndef test_a2():\n    assert fakedep\n' > "$R/harness/unit/test_prop.py"
  git -C "$R" add -A && git -C "$R" commit -qm "$1"
  git -C "$R" checkout -q main
  git -C "$R" merge -q --no-ff -m "Merge $1: tests for $1" "bead/$1"
}

@test "merge: a harness test the copy can't import fails the job by name, keeps no rows, and gain.md gives no after score" {
  dep_tool
  printf 'INC_DEPS=%q\n' "false" >> "$I/tool.env"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  bash "$MI" merge "$R" >/dev/null
  grep -qP '^a_1\tsut/pkg/a.py\t2\tkilled\t' "$F/gain/mutants-harness.tsv"
  cp "$I/state.tsv" "$D/state.before"
  cp "$D/calls" "$D/calls.before"
  merge_dep framer-unit-prop
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"FAILED"* ]]
  grep -q "broken: mutation: couldn't install harness/unit/requirements.txt" "$I/job.log"
  # An install that leaves the module out: the preflight can't collect the
  # test, so the job fails by its name before the tool runs.
  printf 'INC_DEPS=true\n' >> "$I/tool.env"
  run bash "$MI" merge "$R"
  [[ $output == *"FAILED: preflight: 1 of 2 merged tests don't pass unmutated in the copy: harness/unit/test_prop.py::test_a2 (didn't run"* ]]
  grep -q "mutation: preflight: 1 of 2 merged tests don't pass unmutated in the copy: harness/unit/test_prop.py::test_a2" "$I/broken"
  cmp "$D/calls" "$D/calls.before"
  # No no-tests row from the failed run reaches the state or the gain files.
  [ "$(cat "$I/state.tsv")" = "$(cat "$D/state.before")" ]
  ! grep -qP '\tno-tests\t' "$F/gain/mutants-harness.tsv"
  run bash "$MI" status "$R"
  [[ $output == *", FAILED: preflight: 1 of 2 merged tests don't pass unmutated in the copy: harness/unit/test_prop.py::test_a2"* ]]
  printf 'sut/pkg/a.py\t2\t2\t\n' > "$F/gain/harness.tsv"
  printf 'STATUS: done\nRISK: sut/pkg/\n---\n' > "$F/recon/stakes.md"
  run bash "$BATS_TEST_DIRNAME/../framer-run/gain.sh" "$F"
  [ "$status" -eq 0 ]
  [[ $output == *"After: FAILED. The per-merge mutation run broke"*"harness/unit/test_prop.py::test_a2"* ]]
  [[ $output != *"scored mutants: before"* ]]
}

# A preflight that passes still leaves the tool's own collection check:
# here the tool can't import what the preflight could.
@test "merge: a harness the tool can't collect, past a passing preflight, fails the job by name and keeps no rows" {
  dep_tool
  printf 'INC_DEPS=true\n' >> "$I/tool.env"
  mkdir -p "$D/pre/fakedep" && touch "$D/pre/fakedep/__init__.py"
  printf 'INC_PREFLIGHT=%q\n' "PYTHONPATH=$D/pre bash $D/fakepre" >> "$I/tool.env"
  merge_dep framer-unit-prop
  run bash "$MI" merge "$R"
  [[ $output == *"FAILED: the harness tests didn't collect, so no mutant ran: E   ModuleNotFoundError: No module named 'fakedep'"* ]]
  grep -q "mutation: the harness tests didn't collect, so no mutant ran: E   ModuleNotFoundError: No module named 'fakedep'" "$I/broken"
  [ ! -s "$I/state.tsv" ]
}

@test "merge: a requirements file a merge adds reaches the copy before its mutants run, and devbox's env loads" {
  dep_tool
  mkdir -p "$D/bin"
  printf '#!/usr/bin/env bash\necho "$*" >> %q\nmkdir -p "$1/fakedep" && touch "$1/fakedep/__init__.py"\n' "$D/installs" > "$D/fakeinstall"
  printf '#!/usr/bin/env bash\necho "export FRAMER_DEVBOX_SEEN=1"\n' > "$D/bin/devbox"
  chmod +x "$D/fakeinstall" "$D/bin/devbox"
  printf 'INC_DEPS=%q\n' "bash $D/fakeinstall" >> "$I/tool.env"
  echo '{"packages": ["python@3.12"]}' > "$R/devbox.json"
  git -C "$R" add -A && git -C "$R" commit -qm devbox
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  PATH="$D/bin:$PATH" bash "$MI" merge "$R" >/dev/null
  merge_dep framer-unit-prop
  PATH="$D/bin:$PATH" run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [[ $output != *FAILED* ]]
  [ "$(cat "$D/installs")" = "$I/deps $R/.framer/wt/inc/harness/unit/requirements.txt" ]
  grep -q '^.* deps: installed harness/unit/requirements.txt into inc/deps with INC_DEPS$' "$I/job.log"
  grep -qP '^a_2\tsut/pkg/a.py\t2\tkilled\t' "$F/gain/mutants-harness.tsv"
  grep -qP '^a_2\tsut/pkg/a.py\tframer-unit-prop\t-\t[0-9]+\tkilled$' "$F/gain/survivor-kills.tsv"
  [ "$(sort -u "$D/calls.devbox")" = 1 ]
  [ ! -e "$I/broken" ]
  # The same requirements aren't installed twice.
  merge_bead framer-unit-b harness/unit/test_b.py test_b1
  PATH="$D/bin:$PATH" bash "$MI" merge "$R" >/dev/null
  [ "$(grep -c . "$D/installs")" -eq 1 ]
}

# testFramer-6w8.22: in smoke run cc-smoke-1 (node:test and StrykerJS) the
# e2e runner installed fast-check from harness/package.json for itself. The
# copy's preflight and tool ran the merged tests with plain node, each
# failed on ERR_MODULE_NOT_FOUND, and the run got no after score. Here both
# run node on the copy's JS tests, as the lane's scripts did.
js_tool() {
  command -v node >/dev/null && command -v npm >/dev/null || skip "needs node and npm"
  export npm_config_offline=true npm_config_cache="$D/npm-cache" npm_config_userconfig=/dev/null \
    npm_config_audit=false npm_config_fund=false npm_config_update_notifier=false
  unset NODE_OPTIONS NODE_PATH FRAMER_JS_DEPS FRAMER_NPM
  mkdir -p "$D/pkgs/fakeprop"
  printf '{"name": "fakeprop", "version": "1.0.0", "type": "module", "main": "index.js"}\n' > "$D/pkgs/fakeprop/package.json"
  printf 'export const prop = () => "held";\n' > "$D/pkgs/fakeprop/index.js"
  # The preflight: node runs each JS test file, and JUnit names its tests.
  cat > "$D/fakejs" <<'SH'
#!/usr/bin/env bash
{ echo '<testsuite>'
  find harness -name '*.test.mjs' | sort | while read -r f; do
    why=''
    out=$(node --test "$f" 2>&1) || { why=$(grep -m1 -oE "Cannot find package '[^']+'" <<<"$out" | tr -d "'"); why=${why:-node failed}; }
    cl=$(echo "${f%.mjs}" | tr / .)
    sed -nE "s/^test\('([^']+)'.*/\1/p" "$f" | while read -r t; do
      if [[ -n $why ]]; then echo "<testcase classname=\"$cl\" name=\"$t\"><failure message=\"$why\"/></testcase>"
      else echo "<testcase classname=\"$cl\" name=\"$t\"/>"; fi
    done
  done
  echo '</testsuite>'; } > "$JUNIT"
SH
  # The tool: its baseline runs the JS tests, then it kills what it's given.
  cat > "$D/fakejsmut" <<'SH'
#!/usr/bin/env bash
echo "$*" >> "$FAKE_CALLS"
node --test $(find harness -name '*.test.mjs') || { echo "Initial test run failed"; exit 1; }
for id in "$@"; do echo "    $id: killed" >> results.txt; done
SH
  printf 'INC_CMD=%q\nINC_RESULTS=%q\nINC_ABORT=\nINC_ENV=\nINC_TEST_EXT=.mjs\nINC_PREFLIGHT=%q\n' "bash $D/fakejsmut" "cat results.txt" "bash $D/fakejs" > "$I/tool.env"
}

# merge_js <bead>: an e2e test that imports fakeprop, which only harness/package.json names.
merge_js() {
  git -C "$R" checkout -qb "bead/$1"
  mkdir -p "$R/harness/e2e"
  printf '{"name": "harness", "private": true, "devDependencies": {"fakeprop": "file:%s"}}\n' "$D/pkgs/fakeprop" > "$R/harness/package.json"
  printf "import test from 'node:test';\nimport assert from 'node:assert/strict';\nimport { prop } from 'fakeprop';\n\ntest('prop holds', () => {\n  assert.equal(prop(), 'held');\n});\n" > "$R/harness/e2e/prop.test.mjs"
  git -C "$R" add -A && git -C "$R" commit -qm "$1"
  git -C "$R" checkout -q main
  git -C "$R" merge -q --no-ff -m "Merge $1: tests for $1" "bead/$1"
}

@test "merge: a JS test that imports a package only harness/package.json names passes the copy's preflight and tool run" {
  js_tool
  merge_js framer-cap-e2e-runner
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [[ $output != *FAILED* ]]
  grep -q "deps: installed harness/package.json into inc/deps/js with npm install" "$I/job.log"
  grep -q "preflight: ok, 1 of 1 merged tests passed in the copy" "$I/job.log"
  grep -qP '^a_1\tsut/pkg/a.py\t2\tkilled\t' "$F/gain/mutants-harness.tsv"
  [ ! -e "$I/broken" ]
  # The copy holds no package of the harness's own. A plain node run there
  # still fails, so the job's env is what loads it.
  cd "$I/work"
  run node --test harness/e2e/prop.test.mjs
  [ "$status" -ne 0 ]
  [[ $output == *"Cannot find package 'fakeprop'"* ]]
}

# node:test names hold spaces. The FAILED line named none of them in a run
# like cc-smoke-1, only "see run.log".
@test "merge: a JS test the copy still can't load fails the preflight by its full name" {
  js_tool
  printf '#!/usr/bin/env bash\nwhile [[ $1 != --prefix ]]; do shift; done\nmkdir -p "$2/node_modules"\n' > "$D/npm-empty"
  chmod +x "$D/npm-empty"
  merge_js framer-cap-e2e-runner
  FRAMER_NPM="$D/npm-empty" run bash "$MI" merge "$R"
  [[ $output == *"FAILED: preflight: 1 of 1 merged tests don't pass unmutated in the copy: harness/e2e/prop.test.mjs::prop holds (failed: Cannot find package fakeprop), see "* ]]
  [ ! -e "$D/calls" ]
}

# cc-smoke-1's failure end to end (testFramer-6w8.24): the measure watch
# sees the missing package, installs the harness's packages into the copy
# again and reruns this preflight, which passes, with no block.
@test "watch: a JS package the copy lacks is repaired by the measure watch's one job, and the preflight passes" {
  js_tool
  printf '#!/usr/bin/env bash\nwhile [[ $1 != --prefix ]]; do shift; done\nmkdir -p "$2/node_modules"\n' > "$D/npm-empty"
  chmod +x "$D/npm-empty"
  merge_js framer-cap-e2e-runner
  FRAMER_NPM="$D/npm-empty" bash "$MI" merge "$R" > /dev/null
  grep -q 'mutation: preflight: .*Cannot find package fakeprop' "$I/broken"
  W="$BATS_TEST_DIRNAME/../framer-run"
  cd "$R"
  run python3 "$W/watch.py" check "$R"
  [[ $output == *"watch: mutation:preflight repair started as job watch-mutation-preflight"* ]]
  run bash "$W/framer.sh" job wait watch-mutation-preflight 120
  [[ $output == "job watch-mutation-preflight done, exit 0" ]]
  [ ! -e "$I/broken" ]
  grep -q "preflight: ok, 1 of 1 merged tests passed in the copy" "$I/job.log"
  run python3 "$W/watch.py" check "$R"
  [ "$output" = "watch: mutation:preflight repaired" ]
  [ ! -e "$F/blocks.tsv" ]
  [ ! -e "$D/calls" ]
}

@test "merge: an npm install of harness/package.json that fails fails the job by the file's name" {
  js_tool
  merge_js framer-cap-e2e-runner
  FRAMER_NPM=false run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"FAILED: couldn't install harness/package.json with npm install, exit 1, see .framer/logs/mutation/inc/job.log"* ]]
  grep -q "mutation: couldn't install harness/package.json with npm install, exit 1" "$I/broken"
  [ ! -e "$D/calls" ]
}

# The host replay of a fixture build found a second shape: devbox's env
# replaced PYTHONPATH, mutmut's stats run raised BadTestExecutionCommandsException,
# every batch exited 1, and the results it printed were the before copy's.
@test "merge: a batch the tool fails keeps its stale rows out and fails the job by name" {
  cat > "$D/fakemut3" <<'SH'
#!/usr/bin/env bash
echo "$*" >> "$FAKE_CALLS"
for id in "$@"; do echo "    $id: killed" >> results.txt; done
echo "mutmut.runners.harness.BadTestExecutionCommandsException: Failed to run pytest with args: ['-x']"
exit 1
SH
  chmod +x "$D/fakemut3"
  printf 'INC_CMD=%q\nINC_RESULTS=%q\nINC_ABORT=\nINC_ENV=\n' "bash $D/fakemut3" "cat results.txt" > "$I/tool.env"
  pre_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"FAILED: the tool failed 1 of 1 batches, so no row counts: mutmut.runners.harness.BadTestExecutionCommandsException: Failed to run pytest"* ]]
  [ ! -s "$I/state.tsv" ]
  ! grep -qP '\tkilled\t' "$F/gain/mutants-harness.tsv" 2>/dev/null
  grep -q 'mutation: the tool failed 1 of 1 batches' "$I/broken"
}

@test "merge: devbox's env loads before INC_ENV, so its PYTHONPATH can't drop the hook or the deps" {
  dep_tool
  mkdir -p "$D/bin"
  printf '#!/usr/bin/env bash\necho "export PYTHONPATH=/devbox/site"\n' > "$D/bin/devbox"
  printf '#!/usr/bin/env bash\nmkdir -p "$1/fakedep" && touch "$1/fakedep/__init__.py"\n' > "$D/fakeinstall"
  chmod +x "$D/bin/devbox" "$D/fakeinstall"
  printf 'PYTHONPATH=%s${PYTHONPATH:+:$PYTHONPATH}\n' "$D/hook" > "$D/inc.env"
  printf 'INC_DEPS=%q\nINC_ENV=%q\n' "bash $D/fakeinstall" "$D/inc.env" >> "$I/tool.env"
  sed -i 's|^exec bash|echo "$PYTHONPATH" >> "$FAKE_CALLS.path"; exec bash|' "$D/fakemut2"
  echo '{}' > "$R/devbox.json"
  git -C "$R" add -A && git -C "$R" commit -qm devbox
  merge_dep framer-unit-prop
  PATH="$D/bin:$PATH" run bash "$MI" merge "$R"
  [[ $output != *FAILED* ]]
  [ "$(head -1 "$D/calls.path")" = "$D/hook:/devbox/site:$I/deps" ]
}

# The fixture replay's copy read the CLI's main() as no-tests, while the
# gate's kill checks verified 23 kills there.
@test "merge: a kill the gate verified on a merged bead counts after and isn't rerun, and one on a bead not merged doesn't" {
  tool_env
  printf '# mutant\tfile\tbead\ttest\tminute\tresult\n' > "$F/gain/survivor-kills.tsv"
  printf 'a_2\tsut/pkg/a.py\tframer-unit-a\tharness.unit.test_a::test_a1\t5\tkilled\n' >> "$F/gain/survivor-kills.tsv"
  printf 'b_2\tsut/pkg/b.py\tframer-unit-zz\tharness.unit.test_z::test_z\t5\tkilled\n' >> "$F/gain/survivor-kills.tsv"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  merge_bead framer-unit-b harness/unit/test_b.py test_b1
  bash "$MI" merge "$R" >/dev/null
  grep -qP '^a_2\tsut/pkg/a.py\t2\tkilled\t' "$F/gain/mutants-harness.tsv"
  grep -qP '^b_2\tsut/pkg/b.py\t2\tsurvived\t' "$F/gain/mutants-harness.tsv"
  # testFramer-own.185: a mutant main already kills isn't run again.
  [ "$(grep -c '^a_2' "$I/state.tsv")" -eq 0 ]
  [ "$(grep -c -w a_2 "$D/calls")" -eq 0 ]
}

# testFramer-own.181: run 10's e2e tests reached all 11 SUT files at import,
# so each of 10 per-merge jobs queued all 5687 mutants, its last batch ran
# into the budget (exit 124), the job was marked FAILED, and no row was
# kept. The next job started over.

# fn_fixture: mutmut-shaped ids in two functions of a.py, one killed before,
# and a cover command whose report has coverage.py's functions table.
fn_fixture() {
  printf 'def f():\n    return 1\ndef g():\n    return 2\n' > "$R/sut/pkg/a.py"
  git -C "$R" commit -qam "two functions"
  printf 'pkg.a.x_f__mutmut_1\npkg.a.x_f__mutmut_2\npkg.a.x_g__mutmut_1\n' > "$L/before/ran.txt"
  printf 'pkg.a.x_f__mutmut_1\tsut/pkg/a.py\t2\treturn\t1 -> 2\npkg.a.x_f__mutmut_2\tsut/pkg/a.py\t2\treturn\t1 -> None\npkg.a.x_g__mutmut_1\tsut/pkg/a.py\t4\treturn\t2 -> 3\n' > "$L/catalog.tsv"
  printf 'pkg.a.x_f__mutmut_1\tsut/pkg/a.py\t2\tsurvived\t1 -> 2\treturn\npkg.a.x_f__mutmut_2\tsut/pkg/a.py\t2\tkilled\t1 -> None\treturn\npkg.a.x_g__mutmut_1\tsut/pkg/a.py\t4\tno-tests\t2 -> 3\treturn\n' > "$F/gain/mutants-before.tsv"
  cat > "$F/cover-run" <<'SH'
printf '{"files": {"%s/sut/pkg/a.py": {"executed_lines": [1, 2, 3], "missing_lines": [4], "functions": {"f": {"executed_lines": [2]}, "g": {"executed_lines": []}, "": {"executed_lines": [1, 3]}}}}}' "$ROOT" > "$OUT"
SH
}

@test "merge: runs only the live mutants in functions the merged tests entered, never one killed before" {
  tool_env
  fn_fixture
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [ "$(cat "$D/calls")" = "pkg.a.x_f__mutmut_1" ]
  # g never ran and f_2 died before, so publish marks them, and the after
  # score counts all 3.
  grep -qP '^pkg.a.x_g__mutmut_1\tsut/pkg/a.py\t4\tnot-reached\t' "$F/gain/mutants-harness.tsv"
  grep -qP '^pkg.a.x_f__mutmut_2\tsut/pkg/a.py\t2\tkilled-before\t' "$F/gain/mutants-harness.tsv"
  [ "$(bash "$MI" due "$R")" = "" ]
  # Wrap still runs the unreached one, last.
  [ "$(bash "$MI" due "$R" --all)" = pkg.a.x_g__mutmut_1 ]
}

# hang_tool: the fake tool, but a batch holding $FAKE_HANG never ends.
hang_tool() {
  cat > "$D/hangmut" <<'SH'
#!/usr/bin/env bash
for id in "$@"; do [[ $id == "${FAKE_HANG:-none}" ]] && { echo "$*" >> "$FAKE_CALLS"; exec sleep 30; }; done
exec bash "$FAKE_DIR/fakemut" "$@"
SH
  export FAKE_DIR="$D"
  printf 'INC_CMD=%q\nINC_RESULTS=%q\nINC_ABORT=\nINC_ENV=\n' "bash $D/hangmut" "cat results.txt" > "$I/tool.env"
  pre_env
}

@test "merge: a batch the budget cuts keeps the finished batches' rows, isn't FAILED, and the next job runs only the rest" {
  hang_tool
  merge_bead framer-unit-a harness/unit/test_a.py test_a1 test_a2
  FAKE_HANG=a_2 MUTATION_FIRST=1 MUTATION_INC_BUDGET=1 MUTBATCH_MARGIN=54 run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [[ $output != *FAILED* ]]
  [ ! -e "$I/broken" ]
  grep -qP '^a_1\tsut/pkg/a.py\t2\tkilled\t' "$I/state.tsv"
  [ "$(grep -c '^a_2' "$I/state.tsv")" -eq 0 ]
  grep -q 'cut by the stop' "$I"/run-*/batches.txt
  [ "$(bash "$MI" due "$R")" = a_2 ]
  run bash "$MI" merge "$R"
  [ "$(tail -n 1 "$D/calls")" = a_2 ]
  grep -qP '^a_2\tsut/pkg/a.py\t2\tkilled\t' "$I/state.tsv"
}

@test "merge: each batch's rows reach state.tsv as it finishes, so a killed job keeps them" {
  hang_tool
  merge_bead framer-unit-a harness/unit/test_a.py test_a1 test_a2
  FAKE_HANG=a_2 MUTATION_FIRST=1 setsid bash "$MI" merge "$R" > "$D/job.out" 2>&1 &
  job=$!
  for _ in $(seq 1 100); do [[ $(grep -c . "$D/calls" 2>/dev/null) -ge 2 ]] && break; sleep 0.1; done
  [ "$(grep -c . "$D/calls")" -ge 2 ]
  kill -- -"$job" 2>/dev/null || kill "$job"
  wait "$job" || true
  grep -qP '^a_1\tsut/pkg/a.py\t2\tkilled\t' "$I/state.tsv"
  grep -qP '^a_1\tsut/pkg/a.py\t2\tkilled\t' "$F/gain/mutants-harness.tsv"
}

@test "wrap: a merge job that starts while wrap holds the copy leaves its mutants to wrap" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  date +%s > "$I/wrap.stop"
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"wrap owns the mutation run"* ]]
  [ ! -e "$D/calls" ]
  rm "$I/wrap.stop"
  run bash "$MI" wrap "$R" --budget 1
  [ "$status" -eq 0 ]
  # The reached mutants go first, then the ones no merge reached.
  [ "$(head -n 1 "$D/calls")" = "a_1 a_2 b_1 b_2" ]
  [ ! -e "$I/wrap.stop" ]
}

@test "merge: skips the mutants every score leaves out, and wrap takes them last" {
  fn_fixture
  # f_3 changes argparse-free text triage calls wording-only.
  printf 'pkg.a.x_f__mutmut_3\n' >> "$L/before/ran.txt"
  printf 'pkg.a.x_f__mutmut_3\tsut/pkg/a.py\t2\treturn\t1 -> 3\n' >> "$L/catalog.tsv"
  printf 'pkg.a.x_f__mutmut_3\tsut/pkg/a.py\t2\tsurvived\t1 -> 3\tnumber\n' >> "$F/gain/mutants-before.tsv"
  printf '# id\tfile\tline\tchange\tclass\tequivalent\twhy\npkg.a.x_f__mutmut_3\tsut/pkg/a.py\t2\t1 -> 3\twording-only\tno\tw\n' > "$F/gain/survivors-before.tsv"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  # With no copy set up, the job records the merge and its mutants wait.
  bash "$MI" merge "$R" >/dev/null
  [ "$(bash "$MI" due "$R")" = pkg.a.x_f__mutmut_1 ]
  [ "$(bash "$MI" due "$R" --all | paste -sd' ')" = "pkg.a.x_f__mutmut_1 pkg.a.x_g__mutmut_1 pkg.a.x_f__mutmut_3" ]
}

# A tool that fails its baseline on test_flaky while the copy's harness says
# BROKEN, unless pytest deselects it, and logs each call's PYTEST_ADDOPTS.
flaky_tool() {
  cat > "$D/flakymut" <<'SH'
#!/usr/bin/env bash
echo "${PYTEST_ADDOPTS:-}" >> "$FAKE_ADDOPTS"
id=harness/unit/test_flaky.py::test_flaky
if grep -qs BROKEN harness/unit/test_flaky.py && [[ " ${PYTEST_ADDOPTS:-} " != *" --deselect=$id "* ]]; then
  echo "FAILED $id - assert ['null'] == ['1', '2', '3']"
  echo "Failed to run clean test"
  exit 1
fi
exec bash "$FAKE_MUT" "$@"
SH
  chmod +x "$D/flakymut"
  export FAKE_ADDOPTS="$D/addopts" FAKE_MUT="$D/fakemut"
  printf 'INC_CMD=%q\nINC_RESULTS=%q\nINC_ABORT=%q\nINC_ENV=\n' "bash $D/flakymut" "cat results.txt" "Failed to run clean test" > "$I/tool.env"
  pre_env
}

# Run 10's replay deselected the only Android export test at merge 7, and
# every later job and the wrap ran without it (testFramer-own.196).
@test "merge: a test one job deselects runs again in the next job, and only Frank's picks carry over" {
  flaky_tool
  printf 'harness/unit/test_picked.py::test_picked\n' > "$F/deselect.txt"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  printf 'def test_flaky():\n    """BROKEN"""\n' > "$R/harness/unit/test_flaky.py"
  git -C "$R" add -A && git -C "$R" commit -qm flaky
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  grep -q -- '--deselect=harness/unit/test_flaky.py::test_flaky' "$D/addopts"
  grep -qP "^1\tmerge\tharness/unit/test_flaky.py::test_flaky\t.*assert \['null'\]" "$I/deselects.tsv"
  # The next merge fixes the test, and its job runs it.
  : > "$D/addopts"
  printf 'def test_flaky():\n    """fixed"""\n' > "$R/harness/unit/test_flaky.py"
  merge_bead framer-unit-a2 harness/unit/test_a2.py test_a2
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [ -s "$D/addopts" ]
  ! grep -q 'test_flaky' "$D/addopts"
  grep -q -- '--deselect=harness/unit/test_picked.py::test_picked' "$D/addopts"
  # Frank's pick is no job's deselect, so the log doesn't name it.
  ! grep -q test_picked "$I/deselects.tsv"
  [ "$(grep -c test_flaky "$I/deselects.tsv")" -eq 1 ]
}

# mutmut copies harness into mutants/ and never deletes a file, so run 10's
# final Android export test ran at merge 7, where its fixture didn't fit.
@test "merge: the copy's harness and mutants/harness match the tree, with a dropped test and a cache-only dir gone" {
  tool_env
  mkdir -p "$I/work/mutants/harness/unit" "$I/work/mutants/harness/support/old/__pycache__" "$I/work/harness/support/old/__pycache__"
  printf 'def test_stale():\n    pass\n' > "$I/work/mutants/harness/unit/test_stale.py"
  touch "$I/work/mutants/harness/support/old/__pycache__/x.pyc" "$I/work/harness/support/old/__pycache__/x.pyc"
  mkdir -p "$I/work/harness/results" && touch "$I/work/harness/results/unit.xml"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [ ! -e "$I/work/mutants/harness/unit/test_stale.py" ]
  [ -f "$I/work/mutants/harness/unit/test_a.py" ]
  [ ! -e "$I/work/mutants/harness/support/old" ]
  [ ! -e "$I/work/harness/support/old" ]
  # The harness's own output stays.
  [ -f "$I/work/harness/results/unit.xml" ]
}

# A per-mutant runner for the kill matrix: it writes JUnit for the test ids
# it gets, and a test fails when the killers file maps $MUTANT to it.
kill_runner() {
  cat > "$D/fakekill" <<'SH'
#!/usr/bin/env bash
echo "${MUTANT:-base} $*" >> "$FAKE_KCALLS"
{ echo '<testsuite>'
  for n in "$@"; do
    f=${n%%::*} t=${n##*::}
    cl=$(echo "${f%.py}" | tr / .)
    if [[ -n $MUTANT ]] && awk -v id="$MUTANT" -v t="$t" '$1 == id && $2 == t { f = 1 } END { exit !f }' "$FAKE_KILLERS"; then
      echo "<testcase classname=\"$cl\" name=\"$t\"><failure message=\"killed\"/></testcase>"
    else
      echo "<testcase classname=\"$cl\" name=\"$t\"/>"
    fi
  done
  echo '</testsuite>'; } > "$JUNIT"
SH
  chmod +x "$D/fakekill"
  export FAKE_KCALLS="$D/kcalls"
  printf 'INC_KILLS=%q\n' "bash $D/fakekill" >> "$I/tool.env"
}

# Run 10's TRACE judged redundancy on 7 mutants (testFramer-own.195). Each
# merge job now runs the mutants on its new tests' lines against those
# tests, one mutant at a time, and keeps which test failed on which.
@test "merge: the job runs the mutants on its new tests' lines against those tests, and keeps a per-test kill matrix" {
  tool_env
  kill_runner
  printf 'a_2 test_a2\n' >> "$D/killers"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1 test_a2
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  X="$I/matrix"
  # A clean run first, then one run a mutant.
  [ "$(head -n 1 "$D/kcalls")" = "base harness/unit/test_a.py::test_a1 harness/unit/test_a.py::test_a2" ]
  grep -qP '^a_1\tsut/pkg/a.py\tharness.unit.test_a\ttest_a1\tkilled\t1\tharness/unit/test_a.py::test_a1$' "$X/matrix.tsv"
  grep -qP '^a_1\tsut/pkg/a.py\tharness.unit.test_a\ttest_a2\tsurvived\t1\t' "$X/matrix.tsv"
  grep -qP '^a_2\tsut/pkg/a.py\tharness.unit.test_a\ttest_a2\tkilled\t1\t' "$X/matrix.tsv"
  grep -qP '^harness/unit/test_a.py::test_a1\t2$' "$X/candidates.tsv"
  ! grep -q '^b_' "$X/matrix.tsv"
  grep -q 'kill matrix: 2 mutants run against 2 tests' "$I/job.log"
  # The next merge runs its own test, and never reruns a pair it has.
  : > "$D/kcalls"
  merge_bead framer-unit-b harness/unit/test_b.py test_b1
  bash "$MI" merge "$R" >/dev/null
  ! grep -q 'test_a' "$D/kcalls"
  grep -qP '^b_1\tsut/pkg/b.py\tharness.unit.test_b\ttest_b1\tkilled\t2\t' "$X/matrix.tsv"
  [ "$(grep -c '^a_1' "$X/matrix.tsv")" -eq 2 ]
}

# Stryker4s runs every covering test against each mutant and names the
# killers, so the matrix comes from its reports (INC_MTE, testFramer-own.197).
@test "merge: with INC_MTE the matrix comes from the tool's own reports, this job's only" {
  tool_env
  M="$D/mte"
  mkdir -p "$M"
  # The fake tool also writes a report: each id killed by the killers
  # file's test when the harness holds it, else survived, both tests covering.
  cat > "$D/fakemte" <<'SH'
#!/usr/bin/env bash
bash "$FAKE_TOOL" "$@"
python3 - "$FAKE_MTE" "$FAKE_KILLERS" "$@" <<'PY'
import json, os, re, sys, time
out, kfile, ids = sys.argv[1], sys.argv[2], sys.argv[3:]
killers = dict(l.split() for l in open(kfile) if l.strip())
here = {t for p in ("harness/unit/test_a.py",) if os.path.exists(p) for t in re.findall(r"def (test_\w+)", open(p).read())}
nodes = ["harness/unit/test_a.py::" + t for t in sorted(here)]
ms = []
for i in ids:
    k = killers.get(i)
    kb = ["harness/unit/test_a.py::" + k] if k in here else []
    ms.append({"id": i, "mutatorName": "x", "location": {"start": {"line": 2, "column": 1}, "end": {"line": 2, "column": 2}},
               "status": "Killed" if kb else "Survived", "killedBy": kb, "coveredBy": nodes, "testsCompleted": len(nodes)})
rep = {"schemaVersion": "2", "thresholds": {"high": 80, "low": 60}, "files": {"pkg/a.py": {"language": "python", "source": "", "mutants": ms}},
       "testFiles": {"harness/unit/test_a.py": {"tests": [{"id": n, "name": "harness.unit.test_a." + n.split("::")[1]} for n in nodes]}}}
json.dump(rep, open(os.path.join(out, "%d.json" % (time.time() * 1000)), "w"))
PY
SH
  export FAKE_TOOL="$D/fakemut" FAKE_MTE="$M"
  printf 'INC_CMD=%q\nINC_MTE=%q\n' "bash $D/fakemte" "$M" >> "$I/tool.env"
  # A report from before this job, with a test no merge holds, stays out.
  printf '{"schemaVersion":"2","thresholds":{"high":80,"low":60},"files":{"pkg/a.py":{"language":"python","source":"","mutants":[{"id":"a_2","mutatorName":"x","location":{"start":{"line":2,"column":1},"end":{"line":2,"column":2}},"status":"Killed","killedBy":["sut/tests/test_old.py::test_old"],"coveredBy":["sut/tests/test_old.py::test_old"],"testsCompleted":1}]}}}' > "$M/old.json"
  touch -d '-1 hour' "$M/old.json"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1 test_c
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  X="$I/matrix"
  grep -qP '^a_1\tsut/pkg/a.py\tharness.unit.test_a\ttest_a1\tkilled\t1\tharness/unit/test_a.py::test_a1$' "$X/matrix.tsv"
  grep -qP '^a_1\tsut/pkg/a.py\tharness.unit.test_a\ttest_c\tsurvived\t1\t' "$X/matrix.tsv"
  grep -qP '^a_2\tsut/pkg/a.py\tharness.unit.test_a\ttest_a1\tsurvived\t1\t' "$X/matrix.tsv"
  ! grep -q test_old "$X/matrix.tsv"
  grep -q 'kill matrix: 1 tool reports, 2 mutants against 2 tests, 1 kills' "$I/job.log"
}

@test "merge: a test's matrix sample takes the mutant its Driver names first, and a test that fails clean is left out" {
  tool_env
  kill_runner
  export KILL_MATRIX_PER_TEST=1
  git -C "$R" checkout -qb bead/framer-unit-s
  printf 'def test_s():\n    """Driver: survivor a_2\n    Proves: it\n    Oracle: doc-1\n    Kind: spec\n    """\n    assert True\n\n\ndef test_bad():\n    assert True\n' > "$R/harness/unit/test_as.py"
  git -C "$R" add -A && git -C "$R" commit -qm s
  git -C "$R" checkout -q main
  git -C "$R" merge -q --no-ff -m "Merge framer-unit-s: tests" bead/framer-unit-s
  # test_bad fails with no mutant at all.
  sed -i 's|^    cl=\(.*\)$|    cl=\1; if [[ $t == test_bad ]]; then echo "<testcase classname=\\"$cl\\" name=\\"$t\\"><failure/></testcase>"; continue; fi|' "$D/fakekill"
  printf 'a_2 test_s\n' >> "$D/killers"
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  X="$I/matrix"
  grep -qP '^a_2\tsut/pkg/a.py\tharness.unit.test_as\ttest_s\tkilled\t' "$X/matrix.tsv"
  ! grep -qP '^a_1\t.*\ttest_s\t' "$X/matrix.tsv"
  ! grep -q 'test_bad' "$X/matrix.tsv"
  grep -q 'kill matrix: harness/unit/test_as.py::test_bad failed with no mutant, so it has no kills' "$I/job.log"
}

# testFramer-own.204: run 11's copy lacked a template, so the Android export
# test failed there, and two jobs ran 1,649 mutants without it. Each job now
# proves the copy runs every merged test unmutated before any mutant runs.
@test "preflight: a merged test that fails unmutated in the copy fails the job loudly by name, and nothing scores" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1 test_a2
  echo "old status" > "$F/status"
  FAKE_PREFAIL=test_a2 run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"FAILED: preflight: 1 of 2 merged tests don't pass unmutated in the copy: harness/unit/test_a.py::test_a2 (failed: TemplateNotFound: page.html)"* ]]
  # The status line says so at once (testFramer-5o8).
  grep -q 'mutation FAILED: preflight: 1 of 2' "$F/status"
  [[ $output == *"2 mutants wait, and this job scores nothing"* ]]
  [ ! -e "$D/calls" ]
  [ ! -s "$I/state.tsv" ]
  grep -q "mutation: preflight: 1 of 2 merged tests don't pass unmutated in the copy: harness/unit/test_a.py::test_a2 (failed: TemplateNotFound: page.html)" "$I/broken"
  grep -q 'harness/unit/test_a.py::test_a2: failed: TemplateNotFound: page.html' "$I"/preflight/*/check.txt
  # It ran as a mutant run does, with mutmut's switch set to no mutant.
  [ "$(cat "$D/precalls")" = framer_preflight ]
  run bash "$MI" status "$R"
  [[ $output == *", FAILED: preflight: 1 of 2 merged tests"* ]]
  printf 'sut/pkg/a.py\t2\t2\t\n' > "$F/gain/harness.tsv"
  printf 'STATUS: done\nRISK: sut/pkg/\n---\n' > "$F/recon/stakes.md"
  run bash "$BATS_TEST_DIRNAME/../framer-run/gain.sh" "$F"
  [[ $output == *"After: FAILED. The per-merge mutation run broke, so this gives no after score: preflight: 1 of 2"* ]]
  # The copy is fixed. The next job passes the preflight, runs and clears it.
  run bash "$MI" merge "$R"
  [ "$(cat "$D/calls")" = "a_1 a_2" ]
  grep -q 'preflight: ok, 2 of 2 merged tests passed in the copy' "$I/job.log"
  [ ! -e "$I/broken" ]
  # And stops saying so once a job works, without the session asking.
  ! grep -q 'mutation FAILED' "$F/status" || false
}

@test "preflight: an unchanged harness, copy and picks skip the next preflight, and a merge reruns it" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  bash "$MI" merge "$R" > /dev/null
  [ "$(grep -c . "$D/precalls")" -eq 1 ]
  # A job with no new merge that still has mutants due.
  : > "$I/state.tsv"
  bash "$MI" merge "$R" > /dev/null
  [ "$(grep -c . "$D/precalls")" -eq 1 ]
  grep -q 'preflight: nothing changed since it passed' "$I/job.log"
  merge_bead framer-unit-b harness/unit/test_b.py test_b1
  bash "$MI" merge "$R" > /dev/null
  [ "$(grep -c . "$D/precalls")" -eq 2 ]
}

# The measure watch's retry (testFramer-6w8.24) proves the copy again with
# no mutant and no new merge, even after a pass it would otherwise reuse.
@test "preflight: alone, it reruns the copy's preflight at main's tip, runs no mutant, and a pass clears inc/broken" {
  run bash "$MI" preflight "$R"
  [ "$status" -eq 3 ]
  [[ $output == *"the inc copy was never set up"* ]]
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1 test_a2
  FAKE_PREFAIL=test_a2 bash "$MI" merge "$R" > /dev/null
  grep -q 'mutation: preflight: 1 of 2' "$I/broken"
  FAKE_PREFAIL=test_a2 run bash "$MI" preflight "$R"
  [ "$status" -eq 1 ]
  [[ $output == *"FAILED: preflight: 1 of 2 merged tests don't pass unmutated in the copy"* ]]
  run bash "$MI" preflight "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"preflight: ok, 2 of 2 merged tests passed in the copy"* ]]
  [ ! -e "$I/broken" ]
  [ ! -e "$D/calls" ]
  # A pass it kept still reruns.
  run bash "$MI" preflight "$R"
  [ "$status" -eq 0 ]
  [ "$(grep -c . "$D/precalls")" -eq 4 ]
  [ ! -e "$D/calls" ]
}

@test "preflight: a tool.env with no preflight command, for a tool that isn't mutmut, fails the job" {
  tool_env
  sed -i '/^INC_PREFLIGHT=/d' "$I/tool.env"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  run bash "$MI" merge "$R"
  [[ $output == *"FAILED: preflight: tool.env has no INC_PREFLIGHT, so nothing proves the copy runs the harness"* ]]
  [ ! -e "$D/calls" ]
}

# merge_hurl <bead>: a bead adding a hurl e2e test, a layer with its own runner.
merge_hurl() {
  git -C "$R" checkout -qb "bead/$1"
  mkdir -p "$R/harness/e2e"
  printf '# Driver: stake 1\n# Proves: it\n# Oracle: doc-1\n# Kind: spec\nGET http://localhost:1/x\nHTTP 200\n' > "$R/harness/e2e/flow.hurl"
  git -C "$R" add -A && git -C "$R" commit -qm "$1"
  git -C "$R" checkout -q main
  git -C "$R" merge -q --no-ff -m "Merge $1: tests for $1" "bead/$1"
}

# Run auto-scala-1: the Stryker4s copy runs sbt alone, so the hurl e2e test
# never reached its JUnit, and every job from merge 5 on failed its
# preflight (testFramer-own.227).
@test "preflight: a test in a layer the tool can't run leaves the preflight, and the job and status name it" {
  tool_env
  echo "INC_TEST_EXT=.py" >> "$I/tool.env"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  merge_hurl framer-e2e-flow
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  grep -q "preflight: ok, 1 of 1 merged tests passed in the copy, 1 the mutation tool can't run (layer e2e)" "$I/job.log"
  [ "$(cat "$I/blind.tsv")" = "$(printf 'harness/e2e/flow.hurl\tflow.hurl\te2e')" ]
  [ ! -e "$I/broken" ]
  [ -s "$D/calls" ]
  run bash "$MI" status "$R"
  [[ $output == *", 1 merged test the mutation tool can't run (layer e2e)"* ]]
  [[ $output != *FAILED* ]]
}

@test "preflight: with no INC_TEST_EXT for an unknown tool every test counts, and the failure says how to name the rest" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  merge_hurl framer-e2e-flow
  run bash "$MI" merge "$R"
  [[ $output == *"FAILED: preflight: 1 of 2 merged tests don't pass unmutated in the copy: harness/e2e/flow.hurl::flow.hurl (didn't run"* ]]
  [[ $output == *"tool.env has no INC_TEST_EXT"* ]]
  [ ! -s "$I/blind.tsv" ]
}

@test "preflight: stryker.py's default runs only .scala and .java tests, and a job whose tests it can't run skips the run" {
  tool_env
  cp "$D/fakemut" "$D/stryker.py"
  printf 'INC_CMD=%q\n' "bash $D/stryker.py" >> "$I/tool.env"
  merge_hurl framer-e2e-flow
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [ ! -e "$D/precalls" ]
  grep -q "preflight: no merged test the mutation tool can run, 1 the mutation tool can't run (layer e2e), so nothing to prove" "$I/job.log"
  [ ! -e "$I/broken" ]
}

@test "prep: every job readies the copy's config before the preflight, and devbox's env can't move its JUnit" {
  tool_env
  mkdir -p "$I/work/pkg" "$I/work/mutants/pkg" "$D/bin"
  touch "$I/work/pkg/__init__.py" && echo '<p/>' > "$I/work/pkg/page.html"
  printf '[tool.mutmut]\nsource_paths = ["pkg/a.py"]\npytest_add_cli_args_test_selection = ["harness", "--import-mode=importlib"]\n' > "$I/work/pyproject.toml"
  # devbox's env sets out, as nix's does. In the run 11 replay the JUnit went there.
  printf '#!/usr/bin/env bash\necho "export out=%s/devbox-out"\n' "$D" > "$D/bin/devbox"
  chmod +x "$D/bin/devbox"
  echo '{}' > "$R/devbox.json"
  git -C "$R" add -A && git -C "$R" commit -qm devbox
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  PATH="$D/bin:$PATH" bash "$MI" merge "$R" > /dev/null
  grep -q 'preflight: ok, 1 of 1 merged tests passed in the copy' "$I/job.log"
  [ ! -e "$D/devbox-out" ]
  grep -q 'PREP: also_copy gets 1 package data file: pkg/page.html' "$I/job.log"
  [ -f "$I/work/mutants/pkg/page.html" ]
  grep -q '^pytest_add_cli_args = \["--import-mode=importlib"\]$' "$I/work/pyproject.toml"
}

# testFramer-own.205: run 11's INC_CMD called .venv/bin/mutmut, and the kill
# matrix ran '.venv/bin/ python3', "Is a directory".
@test "kill env: a path-prefixed mutmut puts its dir on PATH, and uv or a plain mutmut keep their prefix" {
  run bash "$MI" _kenv "$R" '. "$ROOT/sut-env.sh" "$ROOT" && .venv/bin/mutmut run --max-children 3'
  [ "$output" = '. "$ROOT/sut-env.sh" "$ROOT" && PATH="$PWD/.venv/bin:$PATH" ' ]
  run bash "$MI" _kenv "$R" 'uv run --with mutmut==3.8.1 mutmut run --max-children 3'
  [ "$output" = 'uv run --with mutmut==3.8.1 ' ]
  run bash "$MI" _kenv "$R" '/opt/v/bin/python -m mutmut run'
  [ "$output" = 'PATH="/opt/v/bin:$PATH" ' ]
  run bash "$MI" _kenv "$R" 'mutmut run'
  [ "$output" = '' ]
  # The derived prefix runs the copy venv's python, from inc/work.
  mkdir -p "$I/work/.venv/bin"
  printf '#!/usr/bin/env bash\necho venv-python "$@"\n' > "$I/work/.venv/bin/python3"
  chmod +x "$I/work/.venv/bin/python3"
  p=$(bash "$MI" _kenv "$R" 'true && .venv/bin/mutmut run')
  run bash -c "cd $(printf %q "$I/work") && $p python3 x"
  [ "$output" = "venv-python x" ]
}

# testFramer-own.204: run 11's copy venv had no pip and uv wasn't on PATH,
# so each requirements install failed and every job was FAILED from T+14.
@test "deps: with no INC_DEPS, no uv and no pip in the copy, the SUT venv's pip installs into inc/deps" {
  tool_env
  mkdir -p "$I/work/.venv/bin" "$R/.venv/bin"
  v=$(python3 -c 'import sys; print("%d.%d" % sys.version_info[:2])')
  printf '#!/usr/bin/env bash\n[[ $1 == -c ]] && { echo %s; exit 0; }\necho "No module named pip" >&2; exit 1\n' "$v" > "$I/work/.venv/bin/python"
  printf '#!/usr/bin/env bash\n[[ $1 == -c ]] && { echo %s; exit 0; }\n[[ $* == "-m pip --version" ]] && exit 0\necho "$*" >> %q\n' "$v" "$D/sutpip" > "$R/.venv/bin/python"
  chmod +x "$I/work/.venv/bin/python" "$R/.venv/bin/python"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  git -C "$R" checkout -qb bead/framer-unit-req
  printf 'hypothesis\n' > "$R/harness/unit/requirements.txt"
  git -C "$R" add -A && git -C "$R" commit -qm req && git -C "$R" checkout -q main
  git -C "$R" merge -q --no-ff -m "Merge framer-unit-req: req" bead/framer-unit-req
  FRAMER_UV=no-such-uv run bash "$MI" merge "$R"
  [[ $output != *FAILED* ]]
  grep -qxF -- "-m pip install -q --disable-pip-version-check --target $I/deps -r $R/.framer/wt/inc/harness/unit/requirements.txt" "$D/sutpip"
  grep -q "deps: installed harness/unit/requirements.txt into inc/deps with the SUT venv's pip" "$I/job.log"
}

# testFramer-own.206: run 11's jobs at merges 10 and 11 ran 1,649 mutants
# with the export test deselected, and those kept their status for good.
@test "requeue: a mutant run while a test was left out reruns in the next job, even one no new merge reaches" {
  flaky_tool
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  printf 'def test_flaky():\n    """BROKEN"""\n' > "$R/harness/unit/test_flaky.py"
  git -C "$R" add -A && git -C "$R" commit -qm flaky
  bash "$MI" merge "$R" > /dev/null
  # a_2 survived with test_flaky left out, so it waits for a full run.
  grep -qP '^a_2\tharness/unit/test_flaky.py::test_flaky$' "$I/partial.tsv"
  ! grep -q '^a_1' "$I/partial.tsv" || false
  [ "$(bash "$MI" due "$R")" = a_2 ]
  run bash "$MI" status "$R"
  [[ $output == *"1 of 4 after-queue mutants run, 1 killed, 1 due now"*"1 ran with a merged test left out and is due again"* ]]
  # gain.md doesn't count it as run.
  printf 'sut/pkg/a.py\t2\t2\t\n' > "$F/gain/harness.tsv"
  printf 'STATUS: done\nRISK: sut/pkg/\n---\n' > "$F/recon/stakes.md"
  touch "$I/wrap.done"
  run bash "$BATS_TEST_DIRNAME/../framer-run/gain.sh" "$F"
  [[ $output == *"Where the harness runs: 1 of 1 killed"* ]]
  [[ $output == *"1 ran while a merged test was left out. Each could still die."* ]]
  # The test is fixed. A merge that reaches only b.py still reruns a_2.
  printf 'def test_flaky():\n    """fixed"""\n' > "$R/harness/unit/test_flaky.py"
  git -C "$R" commit -qam fixed
  merge_bead framer-unit-b harness/unit/test_b.py test_b1
  bash "$MI" merge "$R" > /dev/null
  [ "$(tail -n 1 "$D/calls")" = "b_1 b_2 a_2" ]
  [ ! -s "$I/partial.tsv" ]
  [ "$(bash "$MI" due "$R")" = "" ]
}

# testFramer-own.206: run 11's jobs at merges 18, 20 and 23 ran 0 mutants,
# since reruns, covers, the matrix and the trace used the budget first.
@test "budget: the reruns before the mutants don't use the mutation budget" {
  tool_env
  sed -i '2i sleep 4' "$R/harness/run"
  git -C "$R" commit -qam "slow harness"
  printf 'TRACE_RERUNS=2\n' >> "$F/run.env"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  # 1 minute less a 54 s margin leaves 6 s for the mutants, after 8 s of reruns.
  MUTATION_INC_BUDGET=1 MUTBATCH_MARGIN=54 run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [ "$(cat "$D/calls")" = "a_1 a_2" ]
  grep -qP '^a_1\tsut/pkg/a.py\t2\tkilled\t' "$I/state.tsv"
}

# testFramer-own.207: run 11's gain.md was written at 21:08, before wrap's
# after run started at 21:13, and was never redone.
@test "wrap: gain.md gives no after score until wrap's mutation run ends, and wrap rewrites it" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  bash "$MI" merge "$R" > /dev/null
  printf 'sut/pkg/a.py\t2\t2\t\nsut/pkg/b.py\t2\t2\t\n' > "$F/gain/harness.tsv"
  printf 'STATUS: done\nRISK: sut/pkg/\n---\n' > "$F/recon/stakes.md"
  bash "$BATS_TEST_DIRNAME/../framer-run/gain.sh" "$F" > "$F/gain.md"
  grep -q "After: pending. Wrap's mutation run (mutinc.sh wrap) hasn't finished, so this gives no after score yet" "$F/gain.md"
  ! grep -q 'Over all .* scored mutants' "$F/gain.md" || false
  run bash "$MI" wrap "$R" --budget 1
  [ "$status" -eq 0 ]
  [ -s "$I/wrap.done" ]
  grep -q 'After 1 killed, 25.0%' "$F/gain.md"
  ! grep -q pending "$F/gain.md" || false
  grep -q "gain.md rewritten after wrap's mutation run" "$I/job.log"
}

# testFramer-5o8: run 12's first preflight after harness/support/android_db
# landed failed on "No module named 'android_db'". harness/run loads each
# support env.sh, and the copy now does too.
@test "preflight: a harness support package's env.sh reaches the copy, so its tests import it on the first job" {
  tool_env
  git -C "$R" checkout -qb bead/framer-cap-sup
  mkdir -p "$R/harness/support/fakesup"
  touch "$R/harness/support/fakesup/__init__.py"
  printf '_here=$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)\nexport PYTHONPATH="$_here${PYTHONPATH:+:$PYTHONPATH}"\n' > "$R/harness/support/fakesup/env.sh"
  printf 'import fakesup\n\n\ndef test_s():\n    """Driver: stake 1\n    Proves: it\n    Oracle: doc-1\n    Kind: spec\n    """\n    assert fakesup\n' > "$R/harness/unit/test_sup.py"
  git -C "$R" add -A && git -C "$R" commit -qm sup
  git -C "$R" checkout -q main
  git -C "$R" merge -q --no-ff -m "Merge framer-cap-sup: support" bead/framer-cap-sup
  run bash "$MI" merge "$R"
  [ "$status" -eq 0 ]
  [[ $output != *FAILED* ]]
  grep -q 'preflight: ok, 1 of 1 merged tests passed in the copy' "$I/job.log"
}

# testFramer-ks5: in run 12 a merge job kept the copy's lock when wrap
# began. Wrap timed out inside its 2-minute budget, wrote no wrap.done,
# left gain.md "pending" and removed wrap.stop, so the job ran after the run.
@test "wrap: a lock held past MUTATION_WRAP_LOCK_WAIT fails loudly, keeps wrap.stop, and no merge job runs after" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  bash "$MI" merge "$R" > /dev/null
  printf 'sut/pkg/a.py\t2\t2\t\nsut/pkg/b.py\t2\t2\t\n' > "$F/gain/harness.tsv"
  printf 'STATUS: done\nRISK: sut/pkg/\n---\n' > "$F/recon/stakes.md"
  bash "$BATS_TEST_DIRNAME/../framer-run/gain.sh" "$F" > "$F/gain.md"
  flock "$I/lock" bash -c 'until [ -e "$0/release" ]; do sleep 0.1; done' "$D" &
  holder=$!
  sleep 0.3
  MUTATION_WRAP_LOCK_WAIT=1 run bash "$MI" wrap "$R" --budget 1
  [ "$status" -eq 1 ]
  [[ $output == *"FAILED: wrap's mutation run didn't finish: the copy's lock stayed held past 1s"* ]]
  [ -e "$I/wrap.stop" ] && [ ! -e "$I/wrap.done" ]
  grep -q "mutation: wrap's mutation run didn't finish: the copy's lock stayed held past 1s" "$I/broken"
  grep -q 'After: FAILED' "$F/gain.md"
  ! grep -q pending "$F/gain.md" || false
  touch "$D/release"; wait "$holder"
  # A job queued behind the lock does nothing once it gets it.
  merge_bead framer-unit-b harness/unit/test_b.py test_b1
  : > "$D/calls"
  run bash "$MI" merge "$R"
  [[ $output == *"wrap owns the mutation run, so this merge job does nothing"* ]]
  [ ! -s "$D/calls" ]
  # A wrap that gets the lock runs, clears the failure and scores.
  run bash "$MI" wrap "$R" --budget 1
  [ "$status" -eq 0 ]
  [ -s "$I/wrap.done" ] && [ ! -e "$I/wrap.stop" ]
  ! grep -qs "wrap's mutation run didn't finish" "$I/broken" || false
  grep -q 'Over all .* scored mutants' "$F/gain.md"
}

# testFramer-lag: a gate suite that starts waiting while a merge job is in
# a step it can't stop runs at the job's next yield point, not at its end.
@test "merge: a gate suite that waits mid-job runs at the next yield point, and the job then goes on" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  FAKE_PRESLEEP=2 bash "$MI" merge "$R" > "$D/job.out" 2>&1 &
  job=$!
  for _ in $(seq 100); do [ -s "$D/precalls" ] && break; sleep 0.05; done
  bash -c 'exec 9>> "$0/.framer/logs/suite.lock"; : > "$0/.framer/logs/suite.want.$$"; flock 9; rm -f "$0/.framer/logs/suite.want.$$"; echo "gate $(date +%s%N)" >> "$1"' "$R" "$D/order" &
  gate=$!
  wait "$gate"
  wait "$job"
  echo "job $(stat -c %Y "$I/job.log")000000000" >> "$D/order"
  grep -q 'yield: a gate suite runs before' "$I/job.log"
  # The job went on after the gate suite: its mutants ran.
  [ "$(cat "$D/calls")" = "a_1 a_2" ]
  [ "$(head -n 1 "$D/order" | cut -d' ' -f1)" = gate ]
}

# The fifth run 12 roll-forward: wrap started while a merge job ran a
# 60-mutant batch that took 235 s, and timed out waiting for the copy.
@test "wrap: a merge job in a long batch stops for wrap.stop at once, so wrap gets the copy" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  FAKE_MUTSLEEP=60 bash "$MI" merge "$R" > "$D/job.out" 2>&1 &
  job=$!
  for _ in $(seq 200); do [ -s "$D/calls" ] && break; sleep 0.05; done
  [ -s "$D/calls" ]
  t0=$(date +%s)
  MUTATION_WRAP_LOCK_WAIT=20 run bash "$MI" wrap "$R" --budget 1
  wait "$job" || true
  [ "$status" -eq 0 ]
  (( $(date +%s) - t0 < 50 ))
  [ -s "$I/wrap.done" ] && [ ! -e "$I/wrap.stop" ]
  grep -q 'stopped after [0-9]* s for the stop file' "$I"/run-*/batches.txt
  grep -q 'wrap owns the mutation run, so this job skips its kill matrix and kill trace' "$I/job.log"
}

# The sixth run 12 roll-forward: a merge landed while the last job ran, so
# the job's second pass ran the preflight with the first pass's selection.
@test "preflight: mutmut's default preflight follows the copy's selection as prep sets it" {
  mkdir -p "$I/work/harness/unit" "$I/work/harness/e2e"
  touch "$I/work/harness/unit/test_x.py"
  printf '[tool.mutmut]\nsource_paths = ["pkg/a.py"]\npytest_add_cli_args_test_selection = ["harness/unit"]\n' > "$I/work/pyproject.toml"
  first=$(bash "$MI" _pfdefault "$R")
  touch "$I/work/harness/e2e/test_y.py"
  python3 "$BATS_TEST_DIRNAME/mutprep.py" prep "$I/work" > /dev/null
  second=$(bash "$MI" _pfdefault "$R")
  [[ $first == *"harness/unit"* && $first != *"harness/e2e"* ]]
  [[ $second == *"harness/e2e"* && $second == *"harness/unit"* ]]
  # preflight builds it on each call, and never keeps it between passes.
  grep -q 'local INC_PREFLIGHT=${INC_PREFLIGHT:-}' "$MI"
}

# testFramer-86v: a survivor a later merge reaches has a stale result until
# it reruns. gain.md's range counts it as unknown, not as survived.
@test "gain: a survivor a later merge reached but no job reran widens the range, as a stale result" {
  tool_env
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  bash "$MI" merge "$R" > /dev/null
  merge_bead framer-unit-a2 harness/unit/test_a2.py test_a2
  # A job with no mutation budget records the merge but reruns nothing.
  MUTATION_INC_BUDGET=0 bash "$MI" merge "$R" > /dev/null
  bash "$MI" due "$R" | grep -qx a_2
  date +%s > "$I/wrap.done"
  printf 'sut/pkg/a.py\t2\t2\t\nsut/pkg/b.py\t2\t2\t\n' > "$F/gain/harness.tsv"
  printf 'STATUS: done\nRISK: sut/pkg/\n---\n' > "$F/recon/stakes.md"
  run bash "$BATS_TEST_DIRNAME/../framer-run/gain.sh" "$F"
  [ "$status" -eq 0 ]
  [[ $output == *"1 has a result from before a later merge reached it"* ]]
  [[ $output == *"Over all "*" scored mutants: before "*" After "*" to "*" killed"* ]]
}

# testFramer-own.227: a test the mutation tool can't run never ran against a
# mutant. gain.md names it, and a live mutant it reaches is in the range.
@test "gain: a live mutant a test the tool can't run reaches widens the range, and the left-out section names the test" {
  tool_env
  echo "INC_TEST_EXT=.py" >> "$I/tool.env"
  merge_bead framer-unit-a harness/unit/test_a.py test_a1
  merge_hurl framer-e2e-flow
  bash "$MI" merge "$R" > /dev/null
  [ "$(python3 "$BATS_TEST_DIRNAME/mutfuncs.py" blind "$R")" = a_2 ]
  date +%s > "$I/wrap.done"
  printf 'sut/pkg/a.py\t2\t2\t\nsut/pkg/b.py\t2\t2\t\n' > "$F/gain/harness.tsv"
  printf 'STATUS: done\nRISK: sut/pkg/\n---\n' > "$F/recon/stakes.md"
  run bash "$BATS_TEST_DIRNAME/../framer-run/gain.sh" "$F"
  [ "$status" -eq 0 ]
  [[ $output == *"After 1 to 2 killed, 25.0% to 50.0%."* ]]
  [[ $output == *"1 survived without a merged test that reaches it, one the mutation tool can't run. Each could still die."* ]]
  [[ $output == *"1 harness test ran in no mutation run, since the mutation tool can't run layer e2e: \`harness/e2e/flow.hurl::flow.hurl\`."* ]]
  [[ $output != *"No harness test was left out"* ]]
}
