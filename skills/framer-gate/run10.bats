#!/usr/bin/env bats
# Run 10's gate, replayed through dup-check.sh and route.sh
# (testFramer-own.184, .134). tests/run10-gate holds device-checks' first
# branch (with the --time-offset 15 test), main's tests at that merge, each
# test's coverage of __main__.py, the live mutants on those lines, the kill
# check's ran list, and the gate logs of 14 merged or dropped beads.
#
# Run 10 sent the 15 test back as redundant, though it was the only killer
# of mutmut_697 on line 203. The kill check never ran 697. All 6 survivor
# beads stopped live on the risk-module rule, though .134 says a survivor
# bead with its kills, value bar and duplicate check passed merges.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  DC="$BATS_TEST_DIRNAME/dup-check.sh"
  RT="$BATS_TEST_DIRNAME/route.sh"
  TS="$BATS_TEST_DIRNAME/../framer-run/trace.sh"
  F="$(cd "$BATS_TEST_DIRNAME/../../tests/run10-gate" && pwd)"
  L="$F/logs"
  D="$BATS_TEST_TMPDIR"
}

# device-checks' first branch over main at e7d2afd^1, as the gate saw it.
device_checks() {
  ID=framer-e2e-device-checks
  R="$D/root"
  git init -q -b main "$R"
  mkdir -p "$R/harness/e2e" "$R/harness/component" "$R/.framer/gain" "$R/.framer/logs/kill/$ID"
  printf '.framer/\n' > "$R/.gitignore"
  local f
  for f in e2e/test_date_cutoff.py e2e/test_decrypt_args.py e2e/test_pattern.py component/test_pattern.py; do
    cp "$F/harness/$f" "$R/harness/$f"
  done
  git -C "$R" add -A && git -C "$R" commit -qm main
  git -C "$R" checkout -q -b "bead/$ID"
  cp "$F/harness/e2e/test_device_checks.py" "$R/harness/e2e/"
  git -C "$R" add -A && git -C "$R" commit -qm device-checks
  git -C "$R" checkout -q main
  git -C "$R" worktree add -q "$R/.framer/wt/$ID" "bead/$ID"
  # Each test's recorded coverage stands in for running it.
  printf 'cp "%s/cov/$TEST_NAME.json" "$OUT"\n' "$F" > "$R/.framer/cover-run"
  # The component test runs no __main__.py line, so it records nothing here.
  bash "$TS" covers "$R" --run "$(cat "$R/.framer/cover-run")" --logs "$R/.framer/logs/mutation/inc/covers/main" >/dev/null 2>&1 || true
  cp "$F/mutants-before.tsv" "$R/.framer/gain/"
  cp "$F/kills-ran.txt" "$R/.framer/logs/kill/$ID/"
  : > "$R/.framer/logs/kill/$ID.kills"
  cp "$L/gate-$ID.tests" "$R/.framer/logs/"
}

route() {
  local id=$1 dup=${2:-$L/gate-$1.dup}
  run bash "$RT" --bead "$L/gate-$id.bead" --tests "$L/gate-$id.tests" --brief "$L/gate-$id.brief" \
    --outside "$L/gate-$id.outside" --stakes "$F/stakes.md" --kill "$L/gate-$id.kill" --dup "$dup"
}

@test "run 10: the --time-offset 15 test isn't measured, so it's no longer sent back" {
  device_checks
  run bash "$DC" "$R" "$ID"
  [ "$status" -eq 0 ]
  [[ $output == *"unmeasured: harness/e2e/test_device_checks.py::test_time_offset_15_is_refused adds no line or branch over main, and the kill check ran 0 of the "*" live mutants on its lines, so it can't be judged"* ]]
  [[ $output == *"ok: harness/e2e/test_device_checks.py::test_two_device_types_are_refused is a strict expected failure"* ]]
  [[ $output != *"redundant:"* ]]
}

@test "run 10: with every live mutant on its lines run and none killed, the 15 test would be redundant" {
  device_checks
  cut -f1 "$F/mutants-before.tsv" > "$R/.framer/logs/kill/$ID/kills-ran.txt"
  run bash "$DC" "$R" "$ID"
  [ "$status" -eq 1 ]
  [[ $output == *"redundant: harness/e2e/test_device_checks.py::test_time_offset_15_is_refused adds no unique kill"* ]]
}

@test "run 10: device-checks still stops live on its strict xfail, and the gate log notes the 15 test" {
  device_checks
  bash "$DC" "$R" "$ID" > "$D/dup" || true
  route "$ID" "$D/dup"
  [ "$status" -eq 1 ]
  [ "$(grep -c '^stop:' <<<"$output")" -eq 1 ]
  [[ $output == *"stop: strict expected failure, pins a real bug: harness/e2e/test_device_checks.py:6 test_two_device_types_are_refused"* ]]
  [[ $output == *"note: not measured: harness/e2e/test_device_checks.py::test_time_offset_15_is_refused"* ]]
}

@test "run 10: the 3 survivor beads whose kill and duplicate checks passed merge on their checks" {
  local id
  for id in framer-e2e-surv-main-setup-argument-parser-697 framer-e2e-surv-utility-incrementalmerger-get-json-f-12 \
    framer-e2e-surv-utility-incrementalmerger-has-change-5; do
    route "$id"
    echo "$id: $output"
    [ "$status" -eq 0 ]
    [[ $output != *"stop:"* ]]
    [[ $output == *"note: survivor bead merges on its checks (.134)"* ]]
  done
  route framer-e2e-surv-main-setup-argument-parser-697
  [[ $output == *"its new tests kill Whatsapp_Chat_Exporter.__main__.x_setup_argument_parser__mutmut_697, clear"* ]]
}

@test "run 10: the 3 survivor beads with a survived mutant or a redundant test still stop live" {
  local id
  # validate-args-1 and -28 have a survived line, -20 a redundant test.
  for id in framer-e2e-surv-main-validate-args-1 framer-e2e-surv-main-validate-args-28 framer-e2e-surv-main-validate-args-20; do
    route "$id"
    echo "$id: $output"
    [ "$status" -eq 1 ]
    [[ $output == *"stop: characterization test in a high-risk area"* ]]
    [[ $output != *"note: survivor bead"* ]]
  done
}

@test "run 10: every bead that isn't a survivor bead routes as it did, stop for stop" {
  local id
  for id in framer-cap-e2e-runner framer-e2e-decrypt-args framer-component-merge framer-component-android-contacts \
    framer-e2e-device-checks framer-e2e-date-cutoff framer-e2e-option-checks framer-e2e; do
    route "$id"
    echo "$id: $output"
    diff <(grep -e '^stop:' -e '^route:' "$L/gate-$id.route") <(grep -e '^stop:' -e '^route:' <<<"$output")
  done
}

# testFramer-own.193: the kill check picks the live mutants on the lines the
# new tests run, those sharing a word with the tests first. Line 203's text
# stands in for run 10's __main__.py.
@test "run 10: the kill check's pick puts line 203's live mutants first, and with them run both offset tests are ok" {
  device_checks
  mkdir -p "$R/sut/Whatsapp_Chat_Exporter"
  { for _ in $(seq 1 202); do echo; done
    echo '        "--time-offset", dest="timezone_offset", default=0, type=int, choices=range(-12, 15),'
  } > "$R/sut/Whatsapp_Chat_Exporter/__main__.py"
  run bash "$DC" "$R" "$ID" --covers
  [ "$status" -eq 0 ]
  [ -s "$R/.framer/logs/dup/$ID/covers.head" ]
  echo '[]' > "$D/beads.json"
  python3 "$BATS_TEST_DIRNAME/killpick.py" "$R" "$ID" "$R/.framer/logs/dup/$ID" "$D/beads.json" > "$D/ids" 2> "$D/pick.log"
  ids=$(cat "$D/ids")
  # All 17 live mutants on line 203 lead, 697 and 694 among them.
  head -17 <<<"$ids" | grep -q 'mutmut_697$'
  head -17 <<<"$ids" | grep -q 'mutmut_694$'
  [ "$(head -17 <<<"$ids" | grep -c 'x_setup_argument_parser__mutmut_6[6-9][0-9]$')" -eq 17 ]
  grep -q "^killpick: .* live mutants on the lines $ID's 3 new tests run, " "$D/pick.log"
  # The check ran the first 20 within its budget: 697 died under the 15
  # test and 694 under the 14 test, as on run 10's code.
  head -20 <<<"$ids" > "$R/.framer/logs/kill/$ID/kills-ran.txt"
  printf 'new\tWhatsapp_Chat_Exporter.__main__.x_setup_argument_parser__mutmut_697\tsut/Whatsapp_Chat_Exporter/__main__.py\ttest_device_checks::test_time_offset_15_is_refused\nnew\tWhatsapp_Chat_Exporter.__main__.x_setup_argument_parser__mutmut_694\tsut/Whatsapp_Chat_Exporter/__main__.py\ttest_device_checks::test_time_offset_14_passes_the_check\n' > "$R/.framer/logs/kill/$ID.kills"
  run bash "$DC" "$R" "$ID"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"ok: harness/e2e/test_device_checks.py::test_time_offset_15_is_refused adds 0 lines, 0 branches and 1 kills over main"* ]]
  [[ $output == *"ok: harness/e2e/test_device_checks.py::test_time_offset_14_passes_the_check adds 0 lines, 0 branches and 1 kills over main"* ]]
}

@test "run 10: a mutant main already kills stays out of the pick and counts as measured" {
  device_checks
  run bash "$DC" "$R" "$ID" --covers
  mkdir -p "$R/.framer/logs/mutation/inc/kills"
  printf 'mutant\tfile\tclassname\tname\nWhatsapp_Chat_Exporter.__main__.x_setup_argument_parser__mutmut_697\tsut/Whatsapp_Chat_Exporter/__main__.py\ttest_x\ttest_y\n' > "$R/.framer/logs/mutation/inc/kills/kills.tsv"
  echo '[]' > "$D/beads.json"
  python3 "$BATS_TEST_DIRNAME/killpick.py" "$R" "$ID" "$R/.framer/logs/dup/$ID" "$D/beads.json" > "$D/ids" 2> "$D/pick.log"
  ! grep -q mutmut_697 "$D/ids"
  grep -qx 'Whatsapp_Chat_Exporter.__main__.x_setup_argument_parser__mutmut_697' "$R/.framer/logs/kill/$ID/kills-main.txt"
  # Every other live mutant run and none killed: the 15 test is redundant.
  cp "$D/ids" "$R/.framer/logs/kill/$ID/kills-ran.txt"
  run bash "$DC" "$R" "$ID"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"redundant: harness/e2e/test_device_checks.py::test_time_offset_15_is_refused"* ]]
}
