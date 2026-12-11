#!/usr/bin/env bats
# deselect-loop.sh reruns a pytest-based tool, deselecting each test that
# fails its clean baseline, until the baseline passes (testFramer-own.95).
# mutmut stops its baseline at the first failure, so on procrastinate one
# deselect a turn used the mutation run's whole budget and ran no mutant.

setup() {
  DL="$BATS_TEST_DIRNAME/deselect-loop.sh"
  T="$BATS_TEST_TMPDIR"
  # A fake tool: its baseline fails on the first listed test that isn't
  # deselected, the way mutmut does, then it runs the mutants.
  cat > "$T/tool" <<'SH'
#!/usr/bin/env bash
echo "addopts: $PYTEST_ADDOPTS"
for t in ${FAKE_FAILS:-}; do
  [[ " $PYTEST_ADDOPTS " == *" --deselect=$t "* ]] && continue
  echo "FAILED $t - AssertionError: nope"
  echo "${FAKE_ABORT:-failed to collect stats. runner returned 1}"
  exit 1
done
echo "${FAKE_DONE:-70 mutants done}"
exit "${FAKE_RC:-0}"
SH
  chmod +x "$T/tool"
  unset PYTEST_ADDOPTS
}

@test "deselects each failing test in turn until the run passes" {
  FAKE_FAILS="tests/a.py::t1 tests/b.py::t2" run bash "$DL" "$T/des.txt" "$T/run.log" -- "$T/tool"
  [ "$status" -eq 0 ]
  [ "$(cat "$T/des.txt")" = $'tests/a.py::t1\ntests/b.py::t2' ]
  grep -q '70 mutants done' "$T/run.log"
  [[ $output == *"round 3: exit 0"* ]]
}

@test "keeps PYTEST_ADDOPTS the caller set" {
  PYTEST_ADDOPTS="-p no:cacheprovider" FAKE_FAILS="tests/a.py::t1" run bash "$DL" "$T/des.txt" "$T/run.log" -- "$T/tool"
  [ "$status" -eq 0 ]
  grep -q 'addopts: -p no:cacheprovider --deselect=tests/a.py::t1' "$T/run.log"
}

@test "starts from the ids already in the file" {
  echo 'tests/a.py::t1' > "$T/des.txt"
  FAKE_FAILS="tests/a.py::t1" run bash "$DL" "$T/des.txt" "$T/run.log" -- "$T/tool"
  [ "$status" -eq 0 ]
  [[ $output == *"round 1: exit 0"* ]]
}

@test "a failure without the abort line is the run's own result, not a baseline" {
  FAKE_FAILS="tests/a.py::t1" FAKE_ABORT="3 mutants survived" run bash "$DL" "$T/des.txt" "$T/run.log" --abort 'failed to collect stats|Failed to run clean test' -- "$T/tool"
  [ "$status" -eq 1 ]
  [ ! -s "$T/des.txt" ]
  [ ! -s "$T/des-why.txt" ]
}

@test "the abort line matches mutmut's clean-test failure too" {
  FAKE_FAILS="tests/a.py::t1" FAKE_ABORT="Failed to run clean test" run bash "$DL" "$T/des.txt" "$T/run.log" --abort 'failed to collect stats|Failed to run clean test' -- "$T/tool"
  [ "$status" -eq 0 ]
  [ "$(cat "$T/des.txt")" = "tests/a.py::t1" ]
}

@test "stops after --rounds and returns the last exit status" {
  FAKE_FAILS="t1 t2 t3 t4" run bash "$DL" "$T/des.txt" "$T/run.log" --rounds 2 -- "$T/tool"
  [ "$status" -eq 1 ]
  [ "$(wc -l < "$T/des.txt")" -eq 2 ]
}

@test "a failing exit with no new FAILED line stops the loop" {
  FAKE_RC=3 run bash "$DL" "$T/des.txt" "$T/run.log" -- "$T/tool"
  [ "$status" -eq 3 ]
  [[ $output == *"round 1: exit 3"* ]]
  [[ $output != *"round 2"* ]]
}

@test "--until past now runs nothing and exits 124" {
  run bash "$DL" "$T/des.txt" "$T/run.log" --until $(( $(date +%s) - 1 )) -- "$T/tool"
  [ "$status" -eq 124 ]
}

@test "--until bounds each round with timeout" {
  printf '#!/usr/bin/env bash\nsleep 5\n' > "$T/slow"; chmod +x "$T/slow"
  start=$(date +%s)
  run bash "$DL" "$T/des.txt" "$T/run.log" --until $(( $(date +%s) + 1 )) -- "$T/slow"
  [ "$status" -eq 124 ]
  [ $(( $(date +%s) - start )) -lt 4 ]
}

@test "a call without -- and a command is a usage error" {
  run bash "$DL" "$T/des.txt" "$T/run.log"
  [ "$status" -eq 2 ]
  run bash "$DL" "$T/des.txt" "$T/run.log" --rounds x -- true
  [ "$status" -eq 2 ]
}

# testFramer-own.118. Run 7's after phase deselected a harness test and
# logged no reason. A rerun of the loop then emptied the log, so the
# failure (a template path missing in mutmut's copy) was gone.
@test "each deselect lands in <file>-why.txt with the FAILED line's reason" {
  FAKE_FAILS="tests/a.py::t1" run bash "$DL" "$T/des.txt" "$T/run.log" -- "$T/tool"
  [ "$status" -eq 0 ]
  [ "$(cat "$T/des-why.txt")" = "tests/a.py::t1	round 1: AssertionError: nope" ]
  [[ $output == *"round 1: exit 1, deselected tests/a.py::t1 (AssertionError: nope)"* ]]
}

@test "a FAILED line with no reason points at the log's round" {
  printf '#!/usr/bin/env bash\n[[ $PYTEST_ADDOPTS == *t1* ]] && exit 0\necho "FAILED tests/a.py::t1"\nexit 1\n' > "$T/bare"
  chmod +x "$T/bare"
  run bash "$DL" "$T/des.txt" "$T/run.log" -- "$T/bare"
  [ "$status" -eq 0 ]
  [ "$(cat "$T/des-why.txt")" = "tests/a.py::t1	round 1: no reason on the FAILED line, see $T/run.log" ]
}

@test "a second call appends to the log, so the first call's failure stays" {
  FAKE_FAILS="tests/a.py::t1" bash "$DL" "$T/des.txt" "$T/run.log" -- "$T/tool"
  FAKE_FAILS="tests/a.py::t1" bash "$DL" "$T/des.txt" "$T/run.log" -- "$T/tool"
  grep -q 'FAILED tests/a.py::t1 - AssertionError: nope' "$T/run.log"
  [ "$(grep -c '^== call ' "$T/run.log")" -eq 2 ]
  [ "$(wc -l < "$T/des-why.txt")" -eq 1 ]
}

# mutmut's clean run prints a traceback and a bare FAILED line, with no
# " - reason". On the host smoke every why line read "no reason" until the
# loop took the traceback's last exception line.
@test "a bare FAILED line takes the reason from the traceback's exception line" {
  cat > "$T/mm" <<'SH'
#!/usr/bin/env bash
[[ $PYTEST_ADDOPTS == *t1* ]] && exit 0
printf '  File "x.py", line 3, in t1\n    d = os.environ["HARNESS_RUN_ID"]\nKeyError: '"'"'HARNESS_RUN_ID'"'"'\n'
printf '=== short test summary info ===\nFAILED tests/a.py::t1\n1 failed\nfailed to collect stats. runner returned 1\n'
exit 1
SH
  chmod +x "$T/mm"
  run bash "$DL" "$T/des.txt" "$T/run.log" -- "$T/mm"
  [ "$status" -eq 0 ]
  [ "$(cat "$T/des-why.txt")" = "tests/a.py::t1	round 1: KeyError: 'HARNESS_RUN_ID'" ]
}

# Smoke run py-smoke-2 (humanize): a parametrized id holds spaces, as
# test_naturalsize[test_args3-1.0 kB]. The loop cut it at the first space,
# and pytest split an unquoted --deselect in two (testFramer-2fw.11).
@test "an id with spaces is deselected whole, quoted as pytest splits PYTEST_ADDOPTS" {
  cat > "$T/pytool" <<'PY'
#!/usr/bin/env python3
import os, shlex, sys
args = shlex.split(os.environ.get("PYTEST_ADDOPTS", ""))
gone = {a[len("--deselect="):] for a in args if a.startswith("--deselect=")}
bad = [a for a in args if not a.startswith("-")]
if bad:
    print("ERROR: file or directory not found: " + bad[0])
    sys.exit(4)
for t in ["tests/f.py::test_size[test_args3-1.0 kB]", "tests/f.py::t2"]:
    if t not in gone:
        print("FAILED " + t + " - AssertionError: nope")
        print("failed to collect stats. runner returned 1")
        sys.exit(1)
print("70 mutants done")
PY
  chmod +x "$T/pytool"
  run bash "$DL" "$T/des.txt" "$T/run.log" -- "$T/pytool"
  [ "$status" -eq 0 ] || { echo "$output"; cat "$T/run.log"; false; }
  [ "$(cat "$T/des.txt")" = $'tests/f.py::test_size[test_args3-1.0 kB]\ntests/f.py::t2' ]
  grep -q $'^tests/f.py::test_size\\[test_args3-1.0 kB\\]\tround 1: AssertionError: nope$' "$T/deselect-why.txt" || grep -q 'AssertionError: nope' "$T/run.log"
}
