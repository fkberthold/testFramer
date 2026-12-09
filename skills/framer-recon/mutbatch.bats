#!/usr/bin/env bats
# mutbatch.sh runs a mutant queue in batches sized by a live time budget:
# it times the first batch, then sizes each next one to what fits before
# the stop (testFramer-own.123). Run 7 tested 108 fixed-sample mutants in
# about a minute and left 25 minutes unused.

setup() {
  MB="$BATS_TEST_DIRNAME/mutbatch.sh"
  T="$BATS_TEST_TMPDIR"
  L="$T/log"
  seq -f 'm.x_f%g__mutmut_1' 1 40 | awk -F'\t' -v OFS='\t' '{ print $1, "sut/a.py", NR, "boundary", "< -> <=" }' > "$T/queue.tsv"
  # A fake tool: records each batch's ids, one call a line.
  cat > "$T/tool" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$FAKE_CALLS"
[[ -z ${FAKE_SLEEP:-} ]] || sleep "$FAKE_SLEEP"
[[ -z ${FAKE_OUT:-} ]] || { echo "$FAKE_OUT"; exit 1; }
EOF
  chmod +x "$T/tool"
  export FAKE_CALLS="$T/calls"
}

@test "a first batch, then the rest sized to fit, every id once" {
  run bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 120 )) "$L" --first 5 -- "$T/tool" run
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$T/calls")" -eq 2 ]
  [ "$(head -1 "$T/calls" | wc -w)" -eq 6 ]
  [ "$(tr ' ' '\n' < "$T/calls" | grep -c mutmut)" -eq 40 ]
  [ "$(wc -l < "$L/ran.txt")" -eq 40 ]
  grep -q '^batch 1: 5 mutants in [0-9]* s' "$L/batches.txt"
  grep -q '^queue done: 40 of 40 mutants in 2 batches' "$L/batches.txt"
}

@test "the budget caps the run before the stop" {
  FAKE_SLEEP=1 run bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 600 )) "$L" --first 5 --budget 0 -- "$T/tool" run
  [ "$status" -eq 124 ]
  [ ! -s "$T/calls" ]
  grep -q '^stopped: 0 of 40 mutants' "$L/batches.txt"
}

@test "past the stop, nothing runs" {
  run bash "$MB" "$T/queue.tsv" $(( $(date +%s) - 1 )) "$L" -- "$T/tool" run
  [ "$status" -eq 124 ]
  [ ! -s "$T/calls" ]
}

@test "a baseline failure stops the run with the tool's output and records nothing" {
  FAKE_OUT='FAILED tests/test_a.py::test_x - KeyError' run bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 120 )) "$L" --first 5 --abort 'FAILED|Failed to run clean test' -- "$T/tool" run
  [ "$status" -eq 1 ]
  [[ $output == *"FAILED tests/test_a.py::test_x"* ]]
  [ ! -s "$L/ran.txt" ]
}

@test "a rerun skips the ids already run" {
  mkdir -p "$L"
  cut -f1 "$T/queue.tsv" | head -30 > "$L/ran.txt"
  run bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 120 )) "$L" --first 5 -- "$T/tool" run
  [ "$status" -eq 0 ]
  [ "$(tr ' ' '\n' < "$T/calls" | grep -c mutmut)" -eq 10 ]
  [ "$(grep -c -e 'm.x_f1__mutmut_1 ' -e 'm.x_f1__mutmut_1$' "$T/calls")" -eq 0 ]
  [ "$(wc -l < "$L/ran.txt")" -eq 40 ]
}

@test "a slow first batch shrinks the next to what fits" {
  MUTBATCH_MARGIN=0 FAKE_SLEEP=2 run bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 6 )) "$L" --first 2 -- "$T/tool" run
  # 2 mutants in 2 s leave about 4 s: the next batch holds at most 3.
  second=$(sed -n 2p "$T/calls" | wc -w)
  [ "$second" -ge 1 ] && [ "$second" -le 4 ]
  grep -q '^stopped: ' "$L/batches.txt"
}

@test "a tool that won't start stops the run and records nothing" {
  run bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 120 )) "$L" -- "$T/no-such-tool" run
  [ "$status" -eq 127 ]
  [ ! -s "$L/ran.txt" ]
  grep -q "^batch 1: the tool didn't start, exit 127" "$L/batches.txt"
}

# testFramer-own.161: in run 9 mutmut couldn't import hypothesis from the
# harness, printed "Failed to collect list of tests" and exit 1, and each
# later job recorded 1550 to 6779 mutants as no-tests in 1 to 2 s.
@test "a batch whose tool can't collect the tests stops the run with exit 65 and records nothing" {
  FAKE_OUT=$'E   ModuleNotFoundError: No module named \x27hypothesis\x27\n39 tests collected, 1 error in 0.12s\nFailed to collect list of tests' \
    run bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 120 )) "$L" --first 5 -- "$T/tool" run
  [ "$status" -eq 65 ]
  [ "$(wc -l < "$T/calls")" -eq 1 ]
  [ ! -s "$L/ran.txt" ]
  grep -q "^batch 1: the tests didn't collect, exit 1, nothing recorded: E   ModuleNotFoundError: No module named 'hypothesis'$" "$L/batches.txt"
  ! grep -q '^queue done' "$L/batches.txt"
}

@test "a batch that collects no tests fails the same way, even with exit 0" {
  printf '#!/usr/bin/env bash\necho "$*" >> "$FAKE_CALLS"\necho "collected 0 items"\necho "no tests ran in 0.01s"\n' > "$T/tool0"
  chmod +x "$T/tool0"
  run bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 120 )) "$L" --first 5 -- "$T/tool0" run
  [ "$status" -eq 65 ]
  [ ! -s "$L/ran.txt" ]
  grep -q "^batch 1: the tests didn't collect, exit 0, nothing recorded: collected 0 items$" "$L/batches.txt"
}

# testFramer-own.181: in run 10 every per-merge job's last batch ran into the
# stop and exited 124, mutinc read that as a tool failure, and 10 jobs kept
# no rows. A cut batch is the clock, not the tool.
@test "a batch the stop cuts is logged as cut, its ids land in cut.txt, and the run exits 124" {
  MUTBATCH_MARGIN=0 FAKE_SLEEP=3 run bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 2 )) "$L" --first 5 -- "$T/tool" run
  [ "$status" -eq 124 ]
  grep -q '^batch 1: 5 mutants in [0-9]* s, cut by the stop, exit 124' "$L/batches.txt"
  [ "$(grep -E '^batch [0-9]+: [0-9]+ mutants in .*, exit [1-9]' "$L/batches.txt" | grep -vc 'cut by the stop')" -eq 0 ]
  [ "$(wc -l < "$L/cut.txt")" -eq 5 ]
  [ "$(head -1 "$L/cut.txt")" = m.x_f1__mutmut_1 ]
}

@test "--each runs after every batch that finished, with a file of that batch's ids" {
  printf '#!/usr/bin/env bash\n{ printf "%%s:" "$1"; paste -sd, "$1"; } >> %q\n' "$T/each.log" > "$T/each"
  chmod +x "$T/each"
  run bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 120 )) "$L" --first 5 --each "bash $T/each" -- "$T/tool" run
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$T/each.log")" -eq 2 ]
  [ "$(head -1 "$T/each.log" | cut -d: -f2 | tr ',' '\n' | wc -l)" -eq 5 ]
  [ "$(cut -d: -f2 "$T/each.log" | tr ',' '\n' | grep -c mutmut)" -eq 40 ]
}

@test "--stop-file stops the run before its next batch" {
  printf '#!/usr/bin/env bash\necho "$*" >> "$FAKE_CALLS"\ntouch %q\n' "$T/stop" > "$T/tool1"
  chmod +x "$T/tool1"
  run bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 120 )) "$L" --first 5 --stop-file "$T/stop" -- "$T/tool1" run
  [ "$status" -eq 124 ]
  [ "$(wc -l < "$T/calls")" -eq 1 ]
  [ "$(wc -l < "$L/ran.txt")" -eq 5 ]
  grep -q '^stopped: 5 of 40 mutants, the stop file' "$L/batches.txt"
}

@test "--batch-secs sizes each batch after the first to fit that many seconds" {
  FAKE_SLEEP=1 run bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 600 )) "$L" --first 5 --batch-secs 2 -- "$T/tool" run
  [ "$status" -eq 0 ]
  # 5 mutants in about 1 s: a 2-second batch holds at most 10, never the other 35.
  second=$(sed -n 2p "$T/calls" | wc -w)
  [ "$second" -ge 2 ] && [ "$second" -le 11 ]
  [ "$(tr ' ' '\n' < "$T/calls" | grep -c mutmut)" -eq 40 ]
}

# In run 10's replay 20 cheap mutants took 1 s, and --batch-secs 60 sized
# the next batch at 1080 costly ones.
@test "--batch-secs grows a batch at most 4 times the last one" {
  seq -f 'm.x_f%g__mutmut_1' 1 200 | awk -v OFS='\t' '{ print $1, "sut/a.py", NR, "boundary", "< -> <=" }' > "$T/q200.tsv"
  run bash "$MB" "$T/q200.tsv" $(( $(date +%s) + 600 )) "$L" --first 5 --batch-secs 60 -- "$T/tool" run
  [ "$status" -eq 0 ]
  [ "$(sed -n 2p "$T/calls" | wc -w)" -eq 21 ]
  [ "$(sed -n 3p "$T/calls" | wc -w)" -eq 81 ]
}

# testFramer-own.206: a deselect round reruns the tool with a test left out,
# and the ids it runs then read survived or no-tests without that test.
@test "each batch run with --deselect ids in PYTEST_ADDOPTS lists them per id, and one with none lists nothing" {
  head -n 3 "$T/queue.tsv" > "$T/q3.tsv"
  run bash "$MB" "$T/q3.tsv" $(( $(date +%s) + 120 )) "$L" --first 1 -- "$T/tool" run
  [ "$status" -eq 0 ]
  [ ! -s "$L/ran-deselect.tsv" ]
  seq -f 'm.x_g%g__mutmut_1' 1 2 > "$T/q2.tsv"
  PYTEST_ADDOPTS='-q --deselect=harness/e2e/test_x.py::test_export --deselect=harness/unit/test_p.py::test_p' \
    run bash "$MB" "$T/q2.tsv" $(( $(date +%s) + 120 )) "$L" --first 1 -- "$T/tool" run
  [ "$status" -eq 0 ]
  [ "$(cat "$L/ran-deselect.tsv")" = "$(printf 'm.x_g1__mutmut_1\tharness/e2e/test_x.py::test_export harness/unit/test_p.py::test_p\nm.x_g2__mutmut_1\tharness/e2e/test_x.py::test_export harness/unit/test_p.py::test_p')" ]
}

# testFramer-lag: a gate suite outranks a per-merge mutation batch.
@test "--yield: a live gate suite want file stops the run before its next batch, and a dead one doesn't" {
  mkdir -p "$T/logs"
  sleep 30 &
  live=$!
  : > "$T/logs/suite.want.$live"
  run bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 120 )) "$L" --first 5 --yield "$T/logs" -- "$T/tool" run
  [ "$status" -eq 124 ]
  [[ $output == *"yielded: 0 of 40 mutants, a gate suite waits for the suite lock"* ]]
  [ ! -s "$T/calls" ]
  kill "$live"; wait "$live" 2>/dev/null || true
  run bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 120 )) "$L" --first 5 --yield "$T/logs" -- "$T/tool" run
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$L/ran.txt")" -eq 40 ]
}

@test "--yield: a batch running when a gate suite starts to wait stops at once, and its ids stay unrun" {
  mkdir -p "$T/logs"
  FAKE_SLEEP=30 bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 120 )) "$L" --first 5 --yield "$T/logs" -- "$T/tool" run > "$T/out" 2>&1 &
  mb=$!
  for _ in $(seq 50); do [ -s "$T/calls" ] && break; sleep 0.1; done
  sleep 30 &
  live=$!
  t0=$(date +%s)
  : > "$T/logs/suite.want.$live"
  rc=0; wait "$mb" || rc=$?
  kill "$live"; wait "$live" 2>/dev/null || true
  [ "$rc" -eq 124 ]
  (( $(date +%s) - t0 < 10 ))
  grep -q 'batch 1: 5 mutants stopped after [0-9]* s for a gate suite, kept out of the results and still due' "$L/batches.txt"
  [ ! -s "$L/ran.txt" ]
}

@test "--stop-file: a batch running when the stop file appears stops at once, and its ids stay unrun" {
  FAKE_SLEEP=30 bash "$MB" "$T/queue.tsv" $(( $(date +%s) + 120 )) "$L" --first 5 --stop-file "$T/stop" -- "$T/tool" run > "$T/out" 2>&1 &
  mb=$!
  for _ in $(seq 50); do [ -s "$T/calls" ] && break; sleep 0.1; done
  t0=$(date +%s)
  touch "$T/stop"
  rc=0; wait "$mb" || rc=$?
  [ "$rc" -eq 124 ]
  (( $(date +%s) - t0 < 10 ))
  grep -q "batch 1: 5 mutants stopped after [0-9]* s for the stop file $T/stop" "$L/batches.txt"
  [ ! -s "$L/ran.txt" ]
}
