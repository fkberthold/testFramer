#!/usr/bin/env bats
# gaps.sh ranks the gaps in the risk modules that a gaps-strategy plan turns
# into test beads: surviving mutants first, then uncovered line ranges, in
# the stakes lane's risk order (testFramer-own.91).

setup() {
  G="$BATS_TEST_DIRNAME/gaps.sh"
  F="$BATS_TEST_TMPDIR/.framer"
  mkdir -p "$F/recon" "$F/gain"
  printf 'STATUS: done\nRISK: sut/app/retry.py, sut/app/jobs/\n---\n' > "$F/recon/stakes.md"
  unset GAPS_MAX
}

@test "survivors come first, grouped by line, then uncovered ranges by size" {
  cat > "$F/gain/mutants-before.tsv" <<'EOF'
# id	file	line	status	mutation
r1	sut/app/retry.py	96	survived	exception -> None
r2	sut/app/retry.py	96	survived	retry -> None
r3	sut/app/retry.py	40	killed	x
r4	sut/app/retry.py	120	survived	"warn" -> "XXwarnXX"
r5	sut/app/retry.py	131	no-tests	x
j1	sut/app/jobs/defer.py	12	survived	return ids -> return None
u1	sut/app/util.py	3	survived	not a risk module
EOF
  printf 'sut/app/retry.py\t60\t66\t130-133,150\nsut/app/jobs/defer.py\t40\t50\t5-14\nsut/app/util.py\t1\t9\t2-9\n' > "$F/gain/before.tsv"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'# rank\ttarget\tkind\tdetail' ]
  [ "${lines[1]}" = $'1\tsut/app/retry.py:96\tsurvived\t2 mutants: exception -> None; retry -> None' ]
  [ "${lines[2]}" = $'2\tsut/app/retry.py:120\tsurvived\t"warn" -> "XXwarnXX"' ]
  [ "${lines[3]}" = $'3\tsut/app/retry.py:130-133\tuncovered\t4 lines' ]
  [ "${lines[4]}" = $'4\tsut/app/retry.py:150\tuncovered\t1 line' ]
  [ "${lines[5]}" = $'5\tsut/app/jobs/defer.py:12\tsurvived\treturn ids -> return None' ]
  [ "${lines[6]}" = $'6\tsut/app/jobs/defer.py:5-14\tuncovered\t10 lines' ]
  [ "${#lines[@]}" -eq 7 ]
}

@test "a no-tests mutant outside every uncovered range is its own target" {
  printf 'r5\tsut/app/retry.py\t131\tno-tests\tx\nr6\tsut/app/retry.py\t20\tno-tests\tflip\n' > "$F/gain/mutants-before.tsv"
  printf 'sut/app/retry.py\t60\t66\t130-133\n' > "$F/gain/before.tsv"
  run bash "$G" "$F"
  [ "${lines[1]}" = $'1\tsut/app/retry.py:20\tno-tests\tflip' ]
  [ "${lines[2]}" = $'2\tsut/app/retry.py:130-133\tuncovered\t4 lines' ]
}

@test "no tests at all: each risk module is one untested target" {
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  [ "${lines[1]}" = $'1\tsut/app/retry.py\tuntested\tno coverage or mutation data' ]
  [ "${lines[2]}" = $'2\tsut/app/jobs/\tuntested\tno coverage or mutation data' ]
}

@test "a fully covered risk module with no survivors gives no target" {
  printf 'sut/app/retry.py\t66\t66\t\nsut/app/jobs/a.py\t9\t10\t4\n' > "$F/gain/before.tsv"
  run bash "$G" "$F"
  [ "${lines[1]}" = $'1\tsut/app/jobs/a.py:4\tuncovered\t1 line' ]
  [ "${#lines[@]}" -eq 2 ]
}

@test "GAPS_MAX caps the list" {
  printf 'sut/app/retry.py\t1\t66\t2,4,6,8,10\n' > "$F/gain/before.tsv"
  GAPS_MAX=3 run bash "$G" "$F"
  [ "${#lines[@]}" -eq 4 ]
}

@test "no RISK line is an error" {
  printf 'STATUS: done\n---\n' > "$F/recon/stakes.md"
  run bash "$G" "$F"
  [ "$status" -eq 1 ]
  [[ $output == *"RISK:"* ]]
}

@test "within a risk directory, files go in hotspot order, then path order (testFramer-own.94)" {
  printf 'sut/app/jobs/a.py\t1\t5\t1-4\nsut/app/jobs/b.py\t1\t5\t1-4\nsut/app/jobs/c.py\t1\t5\t1-4\n' > "$F/gain/before.tsv"
  printf '# rank\tpath\tfixes\tuntested\tchurn\trecent\tlast\n1\tsut/app/jobs/c.py\t4\t1\t9\t1\t2026-01-01\n2\tsut/app/jobs/b.py\t1\t1\t9\t1\t2026-01-01\n' > "$F/recon/hotspots.tsv"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  [[ ${lines[1]} == $'1\tsut/app/retry.py\tuntested\t'* ]]
  [[ ${lines[2]} == $'2\tsut/app/jobs/c.py:1-4\t'* ]]
  [[ ${lines[3]} == $'3\tsut/app/jobs/b.py:1-4\t'* ]]
  [[ ${lines[4]} == $'4\tsut/app/jobs/a.py:1-4\t'* ]]
}
