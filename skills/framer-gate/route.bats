#!/usr/bin/env bats
# Tests for route.sh, which decides whether a checked bead merges on its own
# (route: auto) or goes to Frank's live read (route: live), and says why on
# one "stop:" line per reason (testFramer-own.120).

setup() {
  RT="$BATS_TEST_DIRNAME/route.sh"
  D="$BATS_TEST_TMPDIR"
  printf 'ok: 2 new tests carry provenance and an assertion\n' > "$D/tests"
  printf 'lines: 40, budget 120\nok: brief matches the red run\n' > "$D/brief"
  : > "$D/outside"
  printf 'STATUS: done\nRISK: sut/app/orders.py, sut/app/pay.py\n---\nRISK: sut/app/other.py\n' > "$D/stakes"
  bead test
}

# bd show --json for a bead of kind $1, with labels, description and notes.
bead() {
  local labels=${2:-} notes=${3:-} desc=${4:-"x\n\nOracle: doc-3\nFiles: harness/api/t.py\nProof: break sut/app/menu.py:12"}
  jq -n --arg k "$1" --arg l "$labels" --arg n "$notes" --arg d "$desc" \
    '[{id: "framer-api-orders", labels: ([$k] + ($l | split(",") | map(select(. != "")))), description: ($d | gsub("\\\\n"; "\n")), notes: $n}]' > "$D/bead"
}

route() { run bash "$RT" --bead "$D/bead" --tests "$D/tests" --brief "$D/brief" --outside "$D/outside" --stakes "$D/stakes" "$@"; }

@test "a test bead whose checks all pass merges on its own" {
  route
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
}

@test "a capability whose checks all pass merges on its own when attended (testFramer-own.170)" {
  bead capability
  route
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
}

@test "a capability whose red-run proof failed stops live" {
  bead capability
  printf "mismatch: the bead's Proof names sut/app/menu.py:12, a SUT line, but the red run changed only harness/api/t.py. Break the SUT under sut/, not the test.\nlines: 40, budget 120\n" > "$D/brief"
  route
  [ "$status" -eq 1 ]
  [[ $output == *"stop: capability's red-run proof failed: mismatch: the bead's Proof names sut/app/menu.py:12"* ]]
  [[ ${lines[-1]} == "route: live" ]]
}

@test "a capability with files outside the Files line stops live" {
  bead capability
  echo harness/run > "$D/outside"
  route
  [ "$status" -eq 1 ]
  [[ $output == *"stop: files outside the Files line: harness/run"* ]]
  [[ ${lines[-1]} == "route: live" ]]
}

@test "a capability merges on its own when unattended" {
  bead capability
  route --unattended
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
}

@test "a check that skips stops it, even unattended" {
  printf 'skip: harness/x.rb: no provenance check for this language\nok: 0 new tests carry provenance and an assertion\n' > "$D/tests"
  route --unattended
  [ "$status" -eq 1 ]
  [[ $output == *"stop: check-tests skipped: harness/x.rb: no provenance check for this language"* ]]
}

@test "check-tests that didn't run stops it" {
  printf 'provenance.py: no branch bead/x\n' > "$D/tests"
  route
  [ "$status" -eq 1 ]
  [[ $output == *"stop: check-tests didn't pass: provenance.py: no branch bead/x"* ]]
}

@test "a brief over twice its budget warns, and the warning stops it" {
  printf 'lines: 300, budget 120\nfar over budget: 300 lines, budget 120\nok: brief matches the red run\n' > "$D/brief"
  route
  [ "$status" -eq 1 ]
  [[ $output == *"stop: check-brief warned: far over budget: 300 lines, budget 120"* ]]
}

@test "a brief that fails its check stops it with the mismatch" {
  printf 'mismatch: Fails names test_x, the red log lacks it\nlines: 40, budget 120\n' > "$D/brief"
  route
  [ "$status" -eq 1 ]
  [[ $output == *"stop: check-brief failed: mismatch: Fails names test_x, the red log lacks it"* ]]
}

@test "files outside the Files line stop it" {
  printf 'harness/run\nharness/README.md\n' > "$D/outside"
  route --unattended
  [ "$status" -eq 1 ]
  [[ $output == *"stop: files outside the Files line: harness/run, harness/README.md"* ]]
}

@test "an orchestrator concern stops it with the concern's note" {
  bead test concern $'[claude] evidence\nResult: ok\n[claude] concern: the oracle says 50, the code says 30'
  route --unattended
  [ "$status" -eq 1 ]
  [[ $output == *"stop: orchestrator concern: the oracle says 50, the code says 30"* ]]
}

@test "a strict expected-failure test stops it, since it pins a real bug" {
  printf 'xfail: harness/api/t.py:5 test_bug: strict expected failure, pins a real bug\nok: 1 new tests carry provenance and an assertion\n' > "$D/tests"
  route
  [ "$status" -eq 1 ]
  [[ $output == *"stop: strict expected failure, pins a real bug: harness/api/t.py:5 test_bug"* ]]
}

@test "a characterization test on a risk module stops it, one off the risk modules doesn't" {
  printf 'char: harness/api/t.py:9 test_list: Driver hole sut/app/orders.py:10-14\nok: 1 new tests carry provenance and an assertion\n' > "$D/tests"
  route
  [ "$status" -eq 1 ]
  [[ $output == *"stop: characterization test in a high-risk area: harness/api/t.py:9 test_list (app/orders.py is a risk module)"* ]]
  printf 'char: harness/api/t.py:9 test_list: Driver hole sut/app/other.py:10-14\nok: 1 new tests carry provenance and an assertion\n' > "$D/tests"
  route
  [ "$status" -eq 0 ]
}

@test "a characterization test is high risk by Frank's stake or by the bead's Proof line" {
  printf 'char: harness/api/t.py:9 test_list: Driver stake 2\nok: 1 new tests carry provenance and an assertion\n' > "$D/tests"
  route
  [ "$status" -eq 1 ]
  [[ $output == *"(Driver cites stake 2)"* ]]
  printf 'char: harness/api/t.py:9 test_list: Driver hole sut/app/menu.py:1-3\nok: 1 new tests carry provenance and an assertion\n' > "$D/tests"
  bead test '' '' 'x\n\nFiles: harness/api/t.py\nProof: break sut/app/pay.py:40'
  route
  [ "$status" -eq 1 ]
  [[ $output == *"(app/pay.py is a risk module)"* ]]
}

# testFramer-own.121: a spec test whose oracle doesn't back its assertions
# goes to Frank's live read, and so does one the script can't judge.
@test "a spec test its oracle backs merges on its own" {
  printf 'backed: harness/api/t.py:5 test_x: doc-3 names 402\nok: 1 new tests carry provenance and an assertion\n' > "$D/tests"
  route --unattended
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
}

@test "a spec test its oracle doesn't back stops it, even unattended" {
  printf 'unbacked: harness/api/t.py:5 test_x: asserts 1048576, which doc-13 doesn'"'"'t name\nok: 1 new tests carry provenance and an assertion\n' > "$D/tests"
  route --unattended
  [ "$status" -eq 1 ]
  [[ $output == *"stop: spec test its oracle doesn't back: harness/api/t.py:5 test_x (asserts 1048576, which doc-13 doesn't name)"* ]]
}

@test "a spec test the script can't judge stops it as oracle unclear" {
  printf 'unclear: harness/api/t.py:5 test_x: the assertions hold no value to compare with doc-3\nok: 1 new tests carry provenance and an assertion\n' > "$D/tests"
  route --unattended
  [ "$status" -eq 1 ]
  [[ $output == *"stop: oracle unclear: harness/api/t.py:5 test_x (the assertions hold no value to compare with doc-3)"* ]]
}

@test "an oracle line isn't read as the check's failure" {
  printf 'unclear: harness/api/t.py:5 test_x: why\nprovenance: harness/api/t.py:5 test_x: no Kind line\n' > "$D/tests"
  route
  [[ $output == *"stop: check-tests didn't pass: provenance: harness/api/t.py:5 test_x: no Kind line"* ]]
}

@test "a second rework stops it, counting the original's reworks after merge" {
  bead test '' '[claude] rework by check-tests: provenance: x'
  route
  [ "$status" -eq 0 ]
  bead test '' $'[claude] rework by check-tests: provenance: x\n[frank] rework: wrong oracle'
  route
  [ "$status" -eq 1 ]
  [[ $output == *"stop: second rework of this bead (2 reworks)"* ]]
  bead test '' '[frank] rework: wrong oracle'
  jq '.[0].notes = "[frank] rework after merge: asserts too little"' "$D/bead" > "$D/origin"
  route --origin "$D/origin"
  [ "$status" -eq 1 ]
  [[ $output == *"(2 reworks)"* ]]
}

@test "every reason prints, then route: live" {
  bead capability concern '[claude] concern: odd'
  printf 'a.txt\n' > "$D/outside"
  route
  [ "$status" -eq 1 ]
  [ "${#lines[@]}" -eq 3 ]
  [ "${lines[2]}" = "route: live" ]
}

@test "a missing input file is a usage error" {
  run bash "$RT" --bead "$D/bead" --tests "$D/none" --brief "$D/brief" --outside "$D/outside"
  [ "$status" -eq 2 ]
}

# A capability whose diff is only template copies (testFramer-own.146)
# merges on its own like any other capability now (.170).
@test "template: a capability of template copies merges on its own, and a path outside Files still stops" {
  printf 'template: harness/run cmp identical to .framer/templates/harness/run\ntemplate copy: 1 files cmp identical to their templates\nlines: 0, budget 120\nok: brief matches the red run\n' > "$D/brief"
  bead capability '' '' 'x\n\nFiles: harness/run'
  route
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
  echo harness/other > "$D/outside"
  route
  [ "$status" -eq 1 ]
  [[ $output == *"stop: files outside the Files line: harness/other"* ]]
}

# testFramer-own.134, decided 2026-12-05: a survivor bead merges on its own,
# queued for a later read, when every named mutant dies to a test it added,
# the tests clear the value bar and the duplicate check passes. Run 10 sent
# all 6 survivor beads live on the risk-module rule.
survivor() {
  printf 'char: harness/api/t.py:9 test_list: Driver survivor m.x_f__mutmut_3, survivor m.x_f__mutmut_4\nok: 1 new tests carry provenance and an assertion\n' > "$D/tests"
  bead test '' '' 'x\n\nDriver: survivor m.x_f__mutmut_3, survivor m.x_f__mutmut_4\nFiles: harness/api/t.py\nProof: apply each mutant (sut/app/orders.py:12, 1 -> 2)'
  printf 'kill-check: 1 more survivor dies under bead/x\nkilled m.x_f__mutmut_3 by t::test_list\nkilled m.x_f__mutmut_4 by t::test_list\n' > "$D/kill"
  printf "dup-check: main's footprint from 5 of 5 tests on main\nok: harness/api/t.py::test_list adds 0 lines, 0 branches and 2 kills over main\n" > "$D/dup"
}

@test "survivor: a survivor bead that kills every mutant, clears the bar and adds something merges on its own, and says why" {
  survivor
  route --kill "$D/kill" --dup "$D/dup"
  [ "$status" -eq 0 ]
  [[ $output != *"stop:"* ]]
  [[ $output == *"note: survivor bead merges on its checks (.134): its new tests kill m.x_f__mutmut_3, m.x_f__mutmut_4, clear the value bar and add something over main"* ]]
  [ "${lines[-1]}" = "route: auto" ]
}

@test "survivor: without the kill and duplicate results the risk-module stop stays" {
  survivor
  route
  [ "$status" -eq 1 ]
  [[ $output == *"stop: characterization test in a high-risk area: harness/api/t.py:9 test_list (app/orders.py is a risk module)"* ]]
}

@test "survivor: a named mutant that survives, or that no line says was killed, keeps the stop" {
  survivor
  printf 'killed m.x_f__mutmut_3 by t::test_list\nsurvived m.x_f__mutmut_4: only tests already on main kill it (t::test_old), not the new test\n' > "$D/kill"
  route --kill "$D/kill" --dup "$D/dup"
  [ "$status" -eq 1 ]
  [[ $output == *"stop: characterization test in a high-risk area"* ]]
  printf 'killed m.x_f__mutmut_3 by t::test_list\n' > "$D/kill"
  route --kill "$D/kill" --dup "$D/dup"
  [ "$status" -eq 1 ]
  [[ $output == *"stop: characterization test in a high-risk area"* ]]
}

@test "survivor: a duplicate check that sends a test back, can't measure it or skipped keeps the stop" {
  survivor
  local d
  for d in "redundant: harness/api/t.py::test_list adds no unique kill and no line or branch main's 5 tests don't run" \
    "unmeasured: harness/api/t.py::test_list adds no line or branch over main" \
    "dup-check: couldn't measure harness/api/t.py::test_list: error: no report" \
    "dup-check: no .framer/cover-run, so new tests can't be measured against main. Skipped."; do
    printf '%s\n' "$d" > "$D/dup"
    route --kill "$D/kill" --dup "$D/dup"
    [ "$status" -eq 1 ]
    [[ $output == *"stop: characterization test in a high-risk area"* ]]
  done
}

@test "survivor: a bead that isn't a survivor bead keeps its risk-module stop" {
  survivor
  bead test '' '' 'x\n\nDriver: hole sut/app/orders.py:10-14\nFiles: harness/api/t.py'
  printf 'char: harness/api/t.py:9 test_list: Driver hole sut/app/orders.py:10-14\nok: 1 new tests carry provenance and an assertion\n' > "$D/tests"
  route --kill "$D/kill" --dup "$D/dup"
  [ "$status" -eq 1 ]
  [[ $output == *"stop: characterization test in a high-risk area: harness/api/t.py:9 test_list (app/orders.py is a risk module)"* ]]
}

@test "survivor: a Driver that cites a survivor by file:line gets no waiver" {
  survivor
  bead test '' '' 'x\n\nDriver: survivor sut/app/orders.py:12\nFiles: harness/api/t.py\nTarget: sut/app/orders.py:12'
  route --kill "$D/kill" --dup "$D/dup"
  [ "$status" -eq 1 ]
  [[ $output == *"stop: characterization test in a high-risk area"* ]]
}

@test "survivor: the waiver covers only the risk-module rule, so a strict xfail or a concern still stops" {
  survivor
  printf 'xfail: harness/api/t.py:5 test_bug: strict expected failure, pins a real bug\nchar: harness/api/t.py:9 test_list: Driver survivor m.x_f__mutmut_3\nok: 2 new tests carry provenance and an assertion\n' > "$D/tests"
  route --kill "$D/kill" --dup "$D/dup"
  [ "$status" -eq 1 ]
  [[ $output == *"stop: strict expected failure, pins a real bug: harness/api/t.py:5 test_bug"* ]]
  [[ $output != *"stop: characterization test"* ]]
}

# testFramer-own.184: a test the duplicate check couldn't judge for kills
# merges, and the gate log says it wasn't measured.
@test "not measured: each unmeasured test prints a note, and the bead still merges" {
  printf "dup-check: main's footprint from 6 of 6 tests on main\nunmeasured: harness/api/t.py::test_15 adds no line or branch over main, and the kill check ran 0 of the 3 live mutants on its lines, so it can't be judged\n" > "$D/dup"
  printf 'kill-check: x is not a survivor bead, nothing to check\n' > "$D/kill"
  route --kill "$D/kill" --dup "$D/dup"
  [ "$status" -eq 0 ]
  [[ $output == *"note: not measured: harness/api/t.py::test_15 adds no line or branch over main, and the kill check ran 0 of the 3 live mutants on its lines, so it can't be judged"* ]]
  [ "${lines[-1]}" = "route: auto" ]
}
