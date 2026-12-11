#!/usr/bin/env bats
# testFramer-own.143: the docs lane runs the CLI only after the stand-up
# settles. In run 8 its help run exited 127 at 12:02:12, the stand-up
# finished at 12:02:29, and the lane fell back to reading with no rerun. So
# intent-doc-4's code option stayed unverified, and a TypeError went unfound.

setup() {
  ROOT_RIG="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  A="$ROOT_RIG/agents/framer-docs.md"
  ROOT="$BATS_TEST_TMPDIR/root"
  mkdir -p "$ROOT/.framer/recon" "$ROOT/.claude/skills"
  ln -s "$ROOT_RIG/skills/framer-recon" "$ROOT/.claude/skills/framer-recon"
  export ROOT
}

# The body of the shell block named $1 in the docs lane, placeholders filled.
block() {
  awk -v n="$1" '$0 == "```bash " n { on = 1; next } on && /^```/ { exit } on { print }' "$A" |
    sed -e 's/<command>/echo ran-it/g' -e 's/<id>/t1/g'
}

line_of() { grep -n -m1 -F -x "$1" "$A" | cut -d: -f1; }

@test "docs lane: the wait block comes after the reading steps and before every run" {
  w=$(line_of '```bash docs-wait')
  r=$(line_of '```bash docs-run')
  # Step 8, the last reading step, checks claims against the code.
  s8=$(grep -n -m1 '^8\. Check each claim' "$A" | cut -d: -f1)
  [ -n "$w" ] && [ -n "$r" ] && [ -n "$s8" ]
  [ "$s8" -lt "$w" ]
  [ "$w" -lt "$r" ]
  # Nothing before the wait sources the SUT's environment or runs it.
  ! head -n "$w" "$A" | grep -q -e 'sut-env\.sh' -e 'timeout [0-9]'
}

@test "docs lane: the wait is capped and reads ready.sh, the stand-up's signal" {
  b=$(block docs-wait)
  [[ $b == *'ready.sh'* ]]
  [[ $b == *'recon/standup.md'* ]]
  [[ $b =~ \+\ [0-9]+\ \)\) ]]
  [[ $b == *'until '* ]]
}

@test "docs lane: the wait returns once the stand-up says done" {
  printf 'STATUS: running\nENV: pending\nREADY: pending\n---\n' > "$ROOT/.framer/recon/standup.md"
  ( sleep 2; printf 'STATUS: done\nENV: ready 12:02\nREADY: none\n---\n' > "$ROOT/.framer/recon/standup.md" ) &
  start=$(date +%s)
  run timeout 60 bash -c "$(block docs-wait)"
  wait
  [ "$status" -eq 0 ]
  [[ $output == *'ENV: ready 12:02'* ]]
  [ $(( $(date +%s) - start )) -lt 30 ]
}

@test "docs lane: the run block refuses to run before the stand-up settles" {
  printf 'STATUS: running\nENV: pending\nREADY: pending\n---\n' > "$ROOT/.framer/recon/standup.md"
  run bash -c "$(block docs-run)"
  [[ $output == *'not settled'* ]]
  [[ $output != *'ran-it'* ]]
  [ ! -e "$ROOT/.framer/logs/docs/t1.log" ]
}

@test "docs lane: the run block runs once the stand-up settles" {
  printf 'STATUS: done\nENV: ready 12:02\nREADY: none\n---\n' > "$ROOT/.framer/recon/standup.md"
  run bash -c "$(block docs-run)"
  [[ $output == *'exit 0'* ]]
  grep -q ran-it "$ROOT/.framer/logs/docs/t1.log"
}

@test "docs lane: steps 2 to 8 read only, and a 127 means wait and rerun" {
  grep -q 'Steps 2 to 8 only read' "$A"
  grep -q 'exit 127' "$A"
  grep -q 'run it again' "$A"
}

@test "framer-recon: the docs lane reads while the stand-up runs and waits before it runs the SUT" {
  grep -q 'The docs lane reads while the stand-up runs' "$ROOT_RIG/skills/framer-recon/SKILL.md"
}
