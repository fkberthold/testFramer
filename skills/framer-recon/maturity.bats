#!/usr/bin/env bats
# maturity.sh classifies the SUT's own tests as none, thin or mature from
# numbers, and sets the strategy (testFramer-own.91). A none, thin or
# unknown suite gets a DEFAULT line, risk, with the class and its numbers as
# the reason. Only a mature suite opens a strategy pick (testFramer-own.147).

setup() {
  M="$BATS_TEST_DIRNAME/maturity.sh"
  T="$BATS_TEST_TMPDIR"
  printf 'STATUS: done\nUPDATED: 10:00\nLINE: STAKES: x\nRISK: sut/app/orders.py, sut/app/pay/\n---\nRISK: sut/ignored.py\n' > "$T/stakes.md"
  unset MATURE_LINE MATURE_RISK
}

tsv() { printf '%s\n' "$@" > "$T/cov.tsv"; }

@test "no tests ran is none, strategy a risk default" {
  run bash "$M" 0 - "$T/stakes.md"
  [ "$status" -eq 0 ]
  [[ ${lines[0]} == "MATURITY: none, 0 tests ran"* ]]
  [ "${lines[1]}" = "DEFAULT: strategy: risk (none, 0 tests ran, mature at 80/70) recon/coverage.md" ]
}

@test "no tests with an import baseline is none, and keeps the baseline's figures" {
  tsv $'sut/app/orders.py\t9\t50\t10-50' $'sut/app/pay/card.py\t5\t20\t6-20' $'sut/app/util.py\t30\t30\t'
  run bash "$M" --expect 0 0 "$T/cov.tsv" "$T/stakes.md"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "MATURITY: none, 0 tests ran, 44.0% line (44/100) with no test run, risk modules 20.0% (14/70), mature at 80/70" ]
  [ "${lines[1]}" = "DEFAULT: strategy: risk (none, 0 tests ran, 44.0% line with no test run, risk modules 20.0%, mature at 80/70) recon/coverage.md" ]
}

@test "high line and risk coverage is mature, a strategy pick with rec gaps" {
  tsv '# path covered statements missing' \
    $'sut/app/orders.py\t48\t50\t7-8' \
    $'sut/app/pay/card.py\t30\t30\t' \
    $'sut/app/util.py\t100\t120\t1-20'
  run bash "$M" 412 "$T/cov.tsv" "$T/stakes.md"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "MATURITY: mature, 412 tests ran, 89.0% line (178/200), risk modules 97.5% (78/80), mature at 80/70" ]
  [ "${lines[1]}" = "DECIDE: strategy: risk, gaps (rec gaps) recon/coverage.md" ]
}

@test "high overall but low risk coverage is thin: tests only on the low-stakes parts" {
  tsv $'sut/app/orders.py\t10\t50\t1-40' \
    $'sut/app/pay/card.py\t5\t30\t1-25' \
    $'sut/app/util.py\t400\t400\t'
  run bash "$M" 90 "$T/cov.tsv" "$T/stakes.md"
  [[ ${lines[0]} == "MATURITY: thin, 90 tests ran, 86.5% line (415/480), risk modules 18.8% (15/80)"* ]]
  [ "${lines[1]}" = "DEFAULT: strategy: risk (thin, 90 tests ran, 86.5% line, risk modules 18.8%, mature at 80/70) recon/coverage.md" ]
}

@test "low line coverage is thin" {
  tsv $'sut/app/orders.py\t45\t50\t1-5' $'sut/app/pay/card.py\t30\t30\t' $'sut/app/util.py\t0\t300\t1-300'
  run bash "$M" 12 "$T/cov.tsv" "$T/stakes.md"
  [[ ${lines[0]} == "MATURITY: thin, 12 tests ran, 19.7% line"* ]]
}

@test "the thresholds come from the environment" {
  tsv $'sut/app/orders.py\t45\t50\t1-5' $'sut/app/pay/card.py\t30\t30\t'
  MATURE_LINE=95 run bash "$M" 12 "$T/cov.tsv" "$T/stakes.md"
  [[ ${lines[0]} == "MATURITY: thin,"*"mature at 95/70" ]]
}

@test "a risk module with no coverage row can't be mature" {
  tsv $'sut/app/orders.py\t50\t50\t' $'sut/app/util.py\t400\t400\t'
  run bash "$M" 30 "$T/cov.tsv" "$T/stakes.md"
  [[ ${lines[0]} == "MATURITY: thin,"*"unmeasured: sut/app/pay/"* ]]
}

@test "unknown coverage with tests that ran is thin" {
  run bash "$M" 30 - "$T/stakes.md"
  [ "${lines[0]}" = "MATURITY: thin, 30 tests ran, coverage unknown, mature at 80/70" ]
  [ "${lines[1]}" = "DEFAULT: strategy: risk (thin, 30 tests ran, coverage unknown, mature at 80/70) recon/coverage.md" ]
}

@test "no RISK line classifies on line coverage alone" {
  printf 'STATUS: done\n---\n' > "$T/stakes.md"
  tsv $'sut/app/util.py\t90\t100\t1-10'
  run bash "$M" 30 "$T/cov.tsv" "$T/stakes.md"
  [[ ${lines[0]} == "MATURITY: mature, 30 tests ran, 90.0% line (90/100), risk modules not named"* ]]
}

@test "a test count that isn't a number is a usage error" {
  run bash "$M" lots - "$T/stakes.md"
  [ "$status" -eq 2 ]
}

# A degraded run can't class the suite (testFramer-own.95). On one run an
# early mutation baseline dropped the tests lane's databases, and coverage
# measured 640 unit tests where the suite holds 1004. It classed a mature
# suite thin, which picked the wrong strategy.

@test "a run with far fewer tests than the tests lane ran is unknown, not thin" {
  tsv $'sut/app/orders.py\t48\t50\t7-8' $'sut/app/pay/card.py\t30\t30\t' $'sut/app/util.py\t60\t120\t1-60'
  run bash "$M" --expect 1004 640 "$T/cov.tsv" "$T/stakes.md"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "MATURITY: unknown, degraded run: 640 of 1004 tests ran, 69.0% line (138/200), risk modules 97.5% (78/80), mature at 80/70" ]
  [ "${lines[1]}" = "DEFAULT: strategy: risk (unknown, degraded run: 640 of 1004 tests ran, 69.0% line, risk modules 97.5%, mature at 80/70) recon/coverage.md" ]
}

@test "a run with rig errors is unknown, even when its numbers look mature" {
  tsv $'sut/app/orders.py\t48\t50\t7-8' $'sut/app/pay/card.py\t30\t30\t' $'sut/app/util.py\t100\t120\t1-20'
  run bash "$M" --errors 247 --expect 1004 1004 "$T/cov.tsv" "$T/stakes.md"
  [ "${lines[0]}" = "MATURITY: unknown, degraded run: 1004 tests ran, 247 rig errors, 89.0% line (178/200), risk modules 97.5% (78/80), mature at 80/70" ]
  [[ ${lines[1]} == "DEFAULT: strategy: risk (unknown, degraded run: 1004 tests ran, 247 rig errors,"* ]]
}

@test "a run within a tenth of the tests lane's count classes as usual" {
  tsv $'sut/app/orders.py\t48\t50\t7-8' $'sut/app/pay/card.py\t30\t30\t' $'sut/app/util.py\t100\t120\t1-20'
  run bash "$M" --expect 1004 1000 "$T/cov.tsv" "$T/stakes.md"
  [[ ${lines[0]} == "MATURITY: mature, 1000 tests ran, 89.0% line"* ]]
  [[ ${lines[1]} == *"(rec gaps)"* ]]
}

@test "no tests ran in a run where the tests lane ran some is unknown, not none" {
  run bash "$M" --expect 1004 0 - "$T/stakes.md"
  [ "${lines[0]}" = "MATURITY: unknown, degraded run: 0 of 1004 tests ran, coverage unknown, mature at 80/70" ]
  [[ ${lines[1]} == "DEFAULT: strategy: risk (unknown,"* ]]
}

@test "zero rig errors and no expected count change nothing" {
  tsv $'sut/app/orders.py\t48\t50\t7-8' $'sut/app/pay/card.py\t30\t30\t' $'sut/app/util.py\t100\t120\t1-20'
  run bash "$M" --errors 0 --expect 0 412 "$T/cov.tsv" "$T/stakes.md"
  [[ ${lines[0]} == "MATURITY: mature, 412 tests ran, 89.0% line"* ]]
}

@test "an option value that isn't a number is a usage error" {
  run bash "$M" --expect lots 30 - "$T/stakes.md"
  [ "$status" -eq 2 ]
  run bash "$M" --bogus 1 30 - "$T/stakes.md"
  [ "$status" -eq 2 ]
}

@test "a low line count is thin, and its default names the numbers without the raw counts" {
  tsv $'sut/app/orders.py\t45\t50\t1-5' $'sut/app/pay/card.py\t30\t30\t' $'sut/app/util.py\t0\t300\t1-300'
  run bash "$M" 12 "$T/cov.tsv" "$T/stakes.md"
  [ "${lines[1]}" = "DEFAULT: strategy: risk (thin, 12 tests ran, 19.7% line, risk modules 93.8%, mature at 80/70) recon/coverage.md" ]
  ! grep -q DECIDE <<<"$output"
}
