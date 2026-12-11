#!/usr/bin/env bats
# Blocks (testFramer-6w8.5): one list of what's stuck, .framer/blocks.tsv,
# raised by the rig's scripts and the health checks and answered from the
# page's strip. framer.sh block raise, clear and list write it through
# blocks.py, and blocks.py answer takes the page's retry, skip, restart or
# typed words.

bats_require_minimum_version 1.5.0

setup() {
  SK="$BATS_TEST_DIRNAME"
  R="$BATS_TEST_TMPDIR/repo"
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  git init -q -b main "$R"
  git -C "$R" commit -q --allow-empty -m first
  mkdir -p "$R/.framer/logs"
  # framer.sh status reads the clock from run.env.
  printf 'CHECK_STOP=75\nUNREAD_CAP=2\n' > "$R/.framer/run.env"
  cd "$R" || return 1
  FRD="$R/.framer"
  B="$FRD/blocks.tsv"
}

teardown() {
  local f
  # Each detached job leads its own process group.
  for f in "$R"/.framer/logs/blocks/*.pid "$FRD"/checked/run.pid; do
    [[ -f $f ]] && kill -- "-$(cat "$f")" 2>/dev/null || true
  done
}

fr() { bash "$SK/framer.sh" "$@"; }
ans() { python3 "$SK/blocks.py" answer "$R" "$@"; }

# A copy of the skills, so a test can swap one script for a stub.
own_skills() {
  mkdir -p "$R/.claude/skills"
  cp -R "$SK" "$SK/../framer-gate" "$SK/../framer-recon" "$R/.claude/skills/"
  SK="$R/.claude/skills/framer-run"
}

# Wait up to 10 s for a file to exist.
wait_file() {
  local _
  for _ in $(seq 100); do [[ -e $1 ]] && return 0; sleep 0.1; done
  return 1
}

col() { awk -F'\t' -v c="$1" -v id="$2" '$1 == id { print $c }' "$B"; }

@test "raise: one row per open block, with id, time, source, kind, state, options and text" {
  run fr block raise measures "checked decisions measured no probe" --source measures-checked
  [ "$status" -eq 0 ]
  [ "$output" = "b1 raised" ]
  [ "$(wc -l < "$B")" -eq 1 ]
  [ "$(awk -F'\t' '{ print NF }' "$B")" -eq 7 ]
  [ "$(cut -f1,3,4,5,6,7 "$B")" = "$(printf 'b1\tmeasures-checked\tmeasures\topen\tskip\tchecked decisions measured no probe')" ]
  (( $(col 2 b1) >= $(date +%s) - 5 ))
  # A raise is an event the orchestrator and the page can wait on.
  grep -qP '^\d+\t\S+\tblock-raised\tb1 measures: checked decisions measured no probe$' "$FRD/events.tsv"
}

@test "raise: the same open kind and source updates the text, and another source is a new row" {
  fr block raise disk-full "disk 91% full" --source disk >/dev/null
  run fr block raise disk-full "disk 95% full" --source disk
  [ "$output" = "b1 updated" ]
  [ "$(wc -l < "$B")" -eq 1 ]
  [ "$(col 7 b1)" = "disk 95% full" ]
  # An update with nothing new leaves the file and the events alone.
  before=$(stat -c %Y.%s "$B")
  run fr block raise disk-full "disk 95% full" --source disk
  [ "$output" = "b1 unchanged" ]
  [ "$(grep -c block-raised "$FRD/events.tsv")" -eq 1 ]
  run fr block raise disk-full "other disk 92% full" --source disk2
  [ "$output" = "b2 raised" ]
  [ "$(wc -l < "$B")" -eq 2 ]
}

@test "raise: a retry command goes to a file of its own, never into blocks.tsv, and adds retry to the options" {
  fr block raise mutation "the per-merge mutation run failed" --source mutinc --retry "echo 'it ran' > ran.txt"
  [ "$(col 6 b1)" = "retry,skip" ]
  [ "$(cat "$R/.framer/logs/blocks/b1.retry")" = "echo 'it ran' > ran.txt" ]
  ! grep -q 'ran.txt' "$B"
  # Options can be named.
  fr block raise session "the session stopped" --source session --options restart,skip
  [ "$(col 6 b2)" = "restart,skip" ]
}

@test "raise: tabs and newlines in the text become spaces, and a bad kind, source or option is refused" {
  fr block raise lint "$(printf 'one\ttwo\nthree')" >/dev/null
  [ "$(col 7 b1)" = "one two three" ]
  [ "$(awk -F'\t' '{ print NF }' "$B")" -eq 7 ]
  run fr block raise "Bad Kind" "x"
  [ "$status" -eq 2 ]
  run fr block raise ok "x" --source 'a b'
  [ "$status" -eq 2 ]
  run fr block raise ok "x" --options 'retry,rm -rf'
  [ "$status" -eq 2 ]
  run fr block raise ok
  [ "$status" -eq 2 ]
  [ "$(wc -l < "$B")" -eq 1 ]
}

@test "clear: by id or by kind and source, and list shows only open blocks" {
  fr block raise disk-full "disk 95% full" --source disk >/dev/null
  fr block raise session "the session stopped" --source session --options restart,skip >/dev/null
  fr block raise precheck "checks couldn't run" --source precheck:framer-api-orders >/dev/null
  run fr block list
  [ "${#lines[@]}" -eq 3 ]
  [ "${lines[1]}" = "b2 session session restart,skip the session stopped" ]
  run fr block clear b1
  [ "$output" = "b1 cleared" ]
  [ "$(col 5 b1)" = cleared ]
  grep -qP '\tblock-cleared\tb1 disk-full$' "$FRD/events.tsv"
  run fr block clear --kind precheck --source precheck:framer-api-orders
  [ "$output" = "b3 cleared" ]
  # Clearing what isn't open says nothing and changes nothing.
  run fr block clear --kind precheck --source precheck:framer-api-orders
  [ -z "$output" ]
  run fr block clear b9
  [ "$status" -eq 1 ]
  run fr block list
  [ "$output" = "b2 session session restart,skip the session stopped" ]
}

@test "answer retry: reruns the stored command detached from the root, marks the block answered, one reply line" {
  fr block raise mutation "the per-merge mutation run failed" --source mutinc --retry 'pwd > retried.txt; sleep 30' >/dev/null
  run ans b1 retry
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  [[ $output == "Retrying b1: pwd > retried.txt; sleep 30. Its log is .framer/logs/blocks/b1.log" ]]
  wait_file "$R/retried.txt"
  [ "$(cat "$R/retried.txt")" = "$R" ]
  [ "$(col 5 b1)" = answered ]
  pid=$(cat "$R/.framer/logs/blocks/b1.pid")
  # Its own session, so the desk's end doesn't take it down.
  [ "$(ps -o sid= -p "$pid" | tr -d ' ')" = "$pid" ]
  grep -qP '\tblock-answered\tb1 retry$' "$FRD/events.tsv"
  # While the retry runs, the same failure raised again waits on it.
  run fr block raise mutation "the per-merge mutation run failed again" --source mutinc
  [ "$output" = "b1 retrying" ]
  [ "$(wc -l < "$B")" -eq 1 ]
  # Once it has ended and the grace has passed, a new failure is a new block.
  kill -- "-$pid"
  run env FRAMER_BLOCK_GRACE=0 bash "$SK/framer.sh" block raise mutation "failed after the retry" --source mutinc
  [ "$output" = "b2 raised" ]
}

@test "answer: words from the page are never run, and a block without a retry says so" {
  fr block raise lint "a check failed" >/dev/null
  run ans b1 retry
  [ "$output" = "b1 has no retry. Press skip, or type what the run should do." ]
  [ "$(col 5 b1)" = open ]
  run ans b1 '$(touch pwned)' '`touch pwned2`'
  [ "$status" -eq 0 ]
  [ ! -e "$R/pwned" ] && [ ! -e "$R/pwned2" ]
  [ ! -e "$R/.framer/logs/blocks/b1.pid" ]
}

@test "answer skip: hides the block until its cause clears, and a raise while skipped adds nothing" {
  fr block raise disk-full "disk 95% full" --source disk >/dev/null
  run ans b1 skip
  [ "$output" = "Skipped b1. It comes back only if its cause clears and returns." ]
  [ "$(col 5 b1)" = skipped ]
  run fr block raise disk-full "disk 96% full" --source disk
  [ "$output" = "b1 skipped" ]
  [ "$(wc -l < "$B")" -eq 1 ]
  [ -z "$(fr block list)" ]
  fr block clear --kind disk-full --source disk
  [ "$(col 5 b1)" = cleared ]
  run fr block raise disk-full "disk 97% full" --source disk
  [ "$output" = "b2 raised" ]
}

@test "answer: an unknown block, a closed one or no words gets a reply and exit 0" {
  run ans b7 retry
  [ "$status" -eq 0 ]
  [ "$output" = "No block b7. Nothing done." ]
  fr block raise disk-full "disk 95% full" --source disk >/dev/null
  ans b1 skip >/dev/null
  run ans b1 retry
  [ "$output" = "b1 is already skipped. Nothing done." ]
  run ans 'b1;x' retry
  [ "$output" = "No block b1;x. Nothing done." ]
  fr block raise disk-full "disk 95% full" --source disk2 >/dev/null
  run ans b2
  [ "$status" -eq 0 ]
  [ "$output" = "b2: say retry, skip, restart or what the run should do." ]
}

@test "answer: typed words go to the steward with the block as target, or say the steward isn't installed" {
  own_skills
  # The rig ships steward.py now, so take it out of this copy for the first half.
  rm "$SK/steward.py"
  fr block raise lint "a check failed" >/dev/null
  run ans b1 rerun the lint with the fix
  [ "$output" = "The steward isn't installed, so typed words can't act yet. Press retry, skip or restart." ]
  [ "$(col 5 b1)" = open ]
  printf 'import sys\nopen(sys.argv[2] + "/steward.argv", "w").write("\\n".join(sys.argv[1:]))\n' > "$SK/steward.py"
  run ans b1 --inbox c12 rerun the lint with the fix
  [ "$output" = "Sent to the steward: rerun the lint with the fix" ]
  [ "$(sed -n 1,4p "$R/steward.argv")" = "$(printf 'submit\n%s\nc12\nblock:b1' "$R")" ]
  [ "$(tail -n +5 "$R/steward.argv" | paste -sd ' ')" = "rerun the lint with the fix" ]
  [ "$(col 5 b1)" = answered ]
  # With no inbox id the steward gets -.
  fr block raise lint "another check failed" --source lint2 >/dev/null
  ans b2 fix it >/dev/null
  [ "$(sed -n 3p "$R/steward.argv")" = "-" ]
}

@test "answer restart: runs framer.sh session restart and marks the block answered" {
  own_skills
  fr block raise session "the session stopped" --source session --options restart,skip >/dev/null
  printf '#!/usr/bin/env bash\necho "$*" > "%s/restart.argv"\necho "session: started, pid 42, sent Resume the run."\n' "$R" > "$SK/framer.sh"
  run ans b1 restart
  [ "$output" = "Restarted the session: started, pid 42, sent Resume the run." ]
  [ "$(cat "$R/restart.argv")" = "session restart" ]
  [ "$(col 5 b1)" = answered ]
}

@test "answer: a needs-frank block is answered from its own boxes, which go to its bead" {
  fr block raise needs-frank "framer-unit-total: which total is right?" --source bead:framer-unit-total --options answer,drop >/dev/null
  run ans b1 answer the second one
  [ "$output" = "b1 is a question for framer-unit-total. Use its Answer or Drop box, which goes to that bead." ]
  [ "$(col 5 b1)" = open ]
}

# The acceptance: a failing measures run shows a block, and retry reruns it.
@test "measures: a stop raises a block whose retry reruns measures --run, and a good measure clears it" {
  own_skills
  mkdir -p "$R/.framer/gain"
  printf '#id\tfile\tline\tstatus\tmutation\nm1\tsut/a.py\t3\tkilled\tx\n' > "$R/.framer/gain/mutants-before.tsv"
  printf 'import json, os, sys\nos.makedirs(sys.argv[2] + "/.framer/checked", exist_ok=True)\njson.dump({"totals": {"after": {"all": {"checked": 2, "unchecked": 1}}}}, open(sys.argv[2] + "/.framer/checked/checked.json", "w"))\n' > "$SK/checked.py"
  run fr measures
  [ "$status" -eq 1 ]
  run fr block list
  [ "$output" = "b1 measures measures-checked retry,skip The run can't plan or wrap: checked decisions measured no probe: no .framer/checked/checked.json. Run framer.sh measures --run" ]
  grep -q 'framer.sh.* measures --run' "$R/.framer/logs/blocks/b1.retry"
  run ans b1 retry
  [[ $output == "Retrying b1: "* ]]
  wait_file "$R/.framer/checked/checked.json"
  run fr measures
  [ "$status" -eq 0 ]
  [ "$(col 5 b1)" = cleared ]
  [ -z "$(fr block list)" ]
}

@test "measures: a stop on the mutation score alone raises a block with no retry" {
  mkdir -p "$R/.framer/checked"
  printf '{"totals": {"after": {"all": {"checked": 2, "unchecked": 1}}}}\n' > "$R/.framer/checked/checked.json"
  run fr measures
  [ "$status" -eq 1 ]
  run fr block list
  [[ $output == "b1 measures measures-mutation skip The run can't plan or wrap: recon's mutation run scored no mutant"* ]]
  [ ! -e "$R/.framer/logs/blocks/b1.retry" ]
}

# Smoke run py-smoke-1 (humanize): mutmut's clean run failed, and skip hid
# the block while the stop held, so the run could never plan. The user's
# skip waives that measure. Until then the stop holds.
@test "measures: the user's skip on a measures block lets the run go on without that measure" {
  mkdir -p "$R/.framer/checked"
  printf '{"totals": {"after": {"all": {"checked": 2, "unchecked": 1}}}}\n' > "$R/.framer/checked/checked.json"
  run fr measures
  [ "$status" -eq 1 ]
  run fr measures
  [ "$status" -eq 1 ]
  run ans b1 skip
  [ "$(col 5 b1)" = skipped ]
  run fr measures
  [ "$status" -eq 0 ]
  [ "$output" = "measures: ok, mutation not measured, skipped by the user, 3 probes reached and measured" ]
  # It stays skipped, and no new block takes its place.
  [ "$(col 5 b1)" = skipped ]
  [ -z "$(fr block list)" ]
}

@test "status: a failed per-merge mutation run raises a block with mutinc's retry, and a working one clears it" {
  mkdir -p "$R/.framer/logs/mutation/inc"
  echo "$(date +%s) mutation: no tests collected" > "$R/.framer/logs/mutation/inc/broken"
  fr status >/dev/null
  run fr block list
  [ "$output" = "b1 mutation mutinc retry,skip The per-merge mutation run failed: no tests collected" ]
  grep -q 'mutinc.sh.* merge ' "$R/.framer/logs/blocks/b1.retry"
  rm "$R/.framer/logs/mutation/inc/broken"
  fr status >/dev/null
  [ "$(col 5 b1)" = cleared ]
}

# The measure watch tries a failed preflight's repair first and raises its
# own block (testFramer-6w8.24), so one cause shows one block.
@test "status: a failed per-merge preflight is the measure watch's, so status names it and raises no mutation block" {
  mkdir -p "$R/.framer/logs/mutation/inc"
  echo "$(date +%s) mutation: preflight: 1 of 2 merged tests don't pass unmutated in the copy" > "$R/.framer/logs/mutation/inc/broken"
  run fr status
  [[ $output == *"mutation FAILED: preflight: 1 of 2 merged tests"* ]]
  run fr block list
  [ -z "$output" ]
  # A later failure of another kind is status's again.
  echo "$(date +%s) mutation: no tests collected" >> "$R/.framer/logs/mutation/inc/broken"
  fr status >/dev/null
  run fr block list
  [ "$output" = "b1 mutation mutinc retry,skip The per-merge mutation run failed: no tests collected" ]
}

@test "status: a failed recon mutation or slow run raises a block whose retry asks the session to rerun it" {
  mkdir -p "$R/.framer/recon"
  printf 'STATUS: failed the copy would not build\n' > "$R/.framer/recon/slow.md"
  printf 'STATUS: failed no tests ran\n' > "$R/.framer/recon/mutation.md"
  fr status >/dev/null
  run fr block list
  [[ $output == *"mutation-run recon-mutation retry,skip The mutation run failed: no tests ran"* ]]
  [[ $output == *"slow-run recon-slow retry,skip The slow run failed: the copy would not build"* ]]
  grep -q 'session send .*framer-recon-slow' "$R"/.framer/logs/blocks/b*.retry
  printf 'STATUS: done\n' > "$R/.framer/recon/slow.md"
  fr status >/dev/null
  run fr block list
  [[ $output != *slow-run* ]]
  [[ $output == *mutation-run* ]]
}

@test "precheck: a bead whose checks can't run raises a block with its retry, and a good run clears it" {
  own_skills
  G="$R/.claude/skills/framer-gate"
  run bash "$G/precheck.sh" bead "$R" framer-api-orders
  [[ $output == "precheck: framer-api-orders's checks couldn't run" ]]
  run fr block list
  [ "$output" = "b1 precheck precheck:framer-api-orders retry,skip The gate's checks for framer-api-orders couldn't run: no branch bead/framer-api-orders" ]
  grep -qF "precheck.sh bead $R framer-api-orders" "$R/.framer/logs/blocks/b1.retry"
  # Stand-in gate snippets that pass, and the branch.
  {
    for s in check-tests:tests check-brief:check kill-check:kill dup-check:dup paths:paths merge-main:merged gate-suite:suite; do
      printf '```bash %s\necho %s=0\n```\n' "${s%%:*}" "${s##*:}"
    done
  } > "$G/SKILL.md"
  git branch bead/framer-api-orders
  run bash "$G/precheck.sh" bead "$R" framer-api-orders
  [ "$output" = "precheck: framer-api-orders checked and its suite run" ]
  [ "$(col 5 b1)" = cleared ]
}
