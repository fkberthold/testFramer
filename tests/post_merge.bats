#!/usr/bin/env bats
# After a merge the orchestrator dispatches first, and the docs, Explore's
# data, the incremental mutation run and the pre-check of the next bead run
# in the background (testFramer-own.150, .149). In run 8 they ran in line,
# and workers sat at 0 of 3 in 25 of 42 build status lines.

bats_require_minimum_version 1.5.0

setup_file() {
  local root base
  root="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  load helpers
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR isolate_home
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR make_fixture_sut
  base="$BATS_FILE_TMPDIR/base"
  "$root/setup_framer.sh" "$base" "$BATS_FILE_TMPDIR/fixture" >/dev/null 2>&1
  cat > "$BATS_FILE_TMPDIR/plan.json" <<'EOF'
{"nodes": [
  {"key": "run", "id": "framer-run", "title": "Run", "type": "epic", "priority": 2, "description": "run"},
  {"key": "a", "id": "framer-unit-a", "title": "Unit a", "labels": ["test"], "priority": 2, "description": "x\n\nFiles: harness/unit/test_a.py"},
  {"key": "b", "id": "framer-unit-b", "title": "Unit b", "labels": ["test"], "priority": 2, "description": "x\n\nFiles: harness/unit/test_b.py"}],
 "edges": [
  {"from_key": "a", "to_key": "run", "type": "parent-child"},
  {"from_key": "b", "to_key": "run", "type": "parent-child"}]}
EOF
  (cd "$base" && bd create --graph "$BATS_FILE_TMPDIR/plan.json" >/dev/null </dev/null &&
    bd close framer-unit-a framer-unit-b >/dev/null </dev/null)
  export HOME XDG_CONFIG_HOME
  export BASE=$base SKILLS="$root/skills"
}

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  W="$BATS_TEST_TMPDIR/work"
  cp -a "$BASE" "$W"
  cd "$W" || return 1
}

fr() { bash "$W/.claude/skills/framer-run/framer.sh" "$@"; }

# merge_at <bead> <seconds ago>: a merge commit for the bead, dated then.
merge_at() {
  local when=$(( $(date +%s) - $2 ))
  git checkout -qb "bead/$1"
  echo "$1" > "$1.txt" && git add "$1.txt" && git commit -qm "$1"
  git checkout -q main
  GIT_COMMITTER_DATE="@$when" git merge -q --no-ff -m "Merge $1: $1" "bead/$1"
}

@test "docs-stale --lag: a bead merged under the lag is the docs agent's, one merged before it still shows" {
  merge_at framer-unit-a 300
  merge_at framer-unit-b 10
  run fr docs-stale
  [ "$status" -eq 1 ]
  [[ $output == *"guide.md lacks framer-unit-b"* ]]
  run fr docs-stale --lag 120
  [ "$status" -eq 1 ]
  [[ $output == *"guide.md lacks framer-unit-a"* ]]
  [[ $output != *"framer-unit-b"* ]]
  printf 'framer-unit-a\n' > .framer/guide.md
  printf 'framer-unit-a\n' > .framer/questions.md
  run fr docs-stale --lag 120
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "gate pick: docs a merge left stale only stop the gate past DOCS_LAG" {
  merge_at framer-unit-a 10
  printf 'framer-unit-b\n' > .framer/guide.md
  printf 'framer-unit-b\n' > .framer/questions.md
  snippet() {
    NAME=$2 awk '
      !on && $0 ~ /^ *```bash / { t = $0; sub(/^ */, "", t); if (t == "```bash " ENVIRON["NAME"]) { on = 1; ind = length($0) - length(t); next } }
      on && $0 ~ /^ *```$/ { exit }
      on { print substr($0, ind + 1) }' "$SKILLS/$1/SKILL.md"
  }
  run bash -c "$(snippet framer-gate pick)" </dev/null
  [ "$status" -eq 0 ]
  [[ $output != docs* ]]
  echo "DOCS_LAG=5" >> .framer/run.env
  run bash -c "$(snippet framer-gate pick)" </dev/null
  [ "${lines[0]}" = docs ]
}

@test "post-merge: starts Explore, mutinc.sh and the pre-check in the background, returns at once, and asks for inc-setup once" {
  merge_at framer-unit-a 5
  mkdir -p .framer/recon && printf 'STATUS: done\n' > .framer/recon/mutation.md
  t0=$(date +%s)
  run fr post-merge framer-unit-a
  [ "$status" -eq 0 ]
  [ $(( $(date +%s) - t0 )) -lt 5 ]
  [[ ${lines[0]} == "post-merge framer-unit-a: "* ]]
  [[ $output == *"inc-setup: start framer-recon-mutation with ROOT=$W and PHASE=inc-setup"* ]]
  run fr post-merge framer-unit-a
  [[ $output != *"inc-setup"* ]]
  # Each background job writes its log, waited on with a cap.
  for f in mutinc.log precheck.log; do
    end=$(( $(date +%s) + 60 ))
    until grep -q . ".framer/logs/$f" 2>/dev/null || [ "$(date +%s)" -ge "$end" ]; do sleep 0.5; done
    grep -q . ".framer/logs/$f"
  done
  end=$(( $(date +%s) + 60 ))
  until grep -q 'mutinc: ' .framer/logs/mutinc.log 2>/dev/null || [ "$(date +%s)" -ge "$end" ]; do sleep 0.5; done
  grep -q "mutinc: the inc copy isn't set up" .framer/logs/mutinc.log
  grep -qP '\tframer-unit-a\t' .framer/logs/mutation/inc/merges.tsv
  # The measure watch ran once the merge's measures were started (testFramer-6w8.24).
  [[ ${lines[0]} == *"the measure watch started in the background" ]]
  end=$(( $(date +%s) + 60 ))
  until [ -s .framer/logs/watch/last.json ] || [ "$(date +%s)" -ge "$end" ]; do sleep 0.5; done
  [ "$(jq -r .runs .framer/logs/watch/last.json)" -ge 1 ]
  [ -z "$(grep -v '^#' .framer/logs/watch/faults.tsv)" ]
  # Wait for the jobs to let go of their locks before the test ends.
  flock -w 60 .framer/logs/mutation/inc/lock true
  flock -w 60 .framer/logs/precheck.lock true
}

@test "post-merge: asks for inc-setup again when mutinc.sh marked the copy broken after setup" {
  merge_at framer-unit-a 5
  mkdir -p .framer/recon .framer/logs/mutation/inc && printf 'STATUS: done\n' > .framer/recon/mutation.md
  touch .framer/logs/mutation/inc/tool.env
  touch -d '-1 min' .framer/logs/mutation/inc/setup.started
  run fr post-merge framer-unit-a
  [[ $output != *"inc-setup"* ]]
  echo "$(date +%s) mutation: the tool ran 0 of 2" > .framer/logs/mutation/inc/broken
  run fr post-merge framer-unit-a
  [[ $output == *"inc-setup: start framer-recon-mutation"* ]]
  # Once asked, it waits for the rerun to fix the copy.
  run fr post-merge framer-unit-a
  [[ $output != *"inc-setup"* ]]
  flock -w 60 .framer/logs/mutation/inc/lock true
  flock -w 60 .framer/logs/precheck.lock true
}

# testFramer-own.161: run 9's per-merge mutation run failed from T+26 on, and
# nothing on the status line said so during the build.
@test "status: says mutation FAILED while mutinc.sh marks the copy broken" {
  mkdir -p .framer/logs/mutation/inc
  run fr status
  [[ $output != *"mutation FAILED"* ]]
  echo "$(date +%s) mutation: the harness tests didn't collect, so no mutant ran: E   ModuleNotFoundError: No module named 'hypothesis'" > .framer/logs/mutation/inc/broken
  run fr status
  [[ $output == *", mutation FAILED: the harness tests didn't collect, so no mutant ran: E   ModuleNotFoundError: No module named 'hypothesis'"* ]]
  grep -q 'mutation FAILED' .framer/status
}

# Live checkpoints (handoff 2026-12-06, section 9): the run saves itself at
# stage boundaries so a later fix replays on real state.
wait_file() { local i; for ((i = 0; i < 100; i++)); do [[ -e $1 ]] && return 0; sleep 0.2; done; return 1; }

@test "checkpoint: saves the working repo at its point, with the run clock" {
  export CK_HOME=$BATS_TEST_TMPDIR/ck
  echo "BUILD_START=$(( $(date +%s) - 1500 ))" >> .framer/run.env
  run fr checkpoint merge-6-pending
  [ "$status" -eq 0 ]
  m=$CK_HOME/work/merge-6-pending/meta.env
  [ -f "$m" ]
  grep -q '^CK_POINT=merge-6-pending$' "$m"
  grep -q '^CK_T=25$' "$m"
  grep -q "checkpoint merge-6-pending at T+25" .framer/logs/checkpoint.log
  # A second save at the same point gets its own name.
  fr checkpoint merge-6-pending
  [ "$(ls "$CK_HOME/work" | grep -c '^merge-6-pending')" -eq 2 ]
}

@test "checkpoint: skips under CHECKPOINT_MIN_FREE_GB and when CHECKPOINT_SAVE=0, and never fails" {
  export CK_HOME=$BATS_TEST_TMPDIR/ck
  echo "CHECKPOINT_MIN_FREE_GB=999999" >> .framer/run.env
  run fr checkpoint after-recon
  [ "$status" -eq 0 ]
  [ ! -e "$CK_HOME/work" ]
  grep -q "checkpoint after-recon skipped: .* GB free, under 999999" .framer/logs/checkpoint.log
  printf 'CHECKPOINT_MIN_FREE_GB=0\nCHECKPOINT_SAVE=0\n' >> .framer/run.env
  run fr checkpoint after-recon
  [ "$status" -eq 0 ]
  [ ! -e "$CK_HOME/work" ]
}

@test "record: the end of recon saves an after-recon checkpoint in the background" {
  export CK_HOME=$BATS_TEST_TMPDIR/ck
  echo "x" > .framer/recon-note.md
  run fr record recon
  [ "$status" -eq 0 ]
  wait_file "$CK_HOME/work/after-recon/meta.env"
  grep -q '^CK_T=0$' "$CK_HOME/work/after-recon/meta.env"
  run fr record standup
  sleep 1
  [ ! -e "$CK_HOME/work/after-standup" ]
}

@test "post-merge: every CHECKPOINT_EVERY merges saves merge-K-pending before the mutation job" {
  export CK_HOME=$BATS_TEST_TMPDIR/ck
  echo "CHECKPOINT_EVERY=2" >> .framer/run.env
  merge_at framer-unit-a 30
  fr post-merge framer-unit-a >/dev/null
  merge_at framer-unit-b 10
  fr post-merge framer-unit-b >/dev/null
  wait_file "$CK_HOME/work/merge-2-pending/meta.env"
  [ ! -e "$CK_HOME/work/merge-1-pending" ]
}

# testFramer-0sf: a batch merges several beads, then starts one post-merge
# for all of them. One that steps over a multiple still saves that checkpoint.
@test "post-merge: a batch's merges log each bead and save the checkpoint they step over" {
  export CK_HOME=$BATS_TEST_TMPDIR/ck
  echo "CHECKPOINT_EVERY=2" >> .framer/run.env
  merge_at framer-unit-a 30
  merge_at framer-unit-b 20
  merge_at framer-unit-c 10
  run fr post-merge framer-unit-a framer-unit-b framer-unit-c
  [ "$status" -eq 0 ]
  [ "$(cut -d' ' -f2 .framer/logs/post-merge.log | paste -sd' ')" = "framer-unit-a framer-unit-b framer-unit-c" ]
  wait_file "$CK_HOME/work/merge-2-pending/meta.env"
  [ ! -e "$CK_HOME/work/merge-3-pending" ]
  flock -w 60 .framer/logs/precheck.lock true
}

@test "recon's own record commit starts the after-recon checkpoint, since it skips framer.sh record" {
  grep -q 'git commit -q -m "framer: record recon".*framer.sh" checkpoint after-recon' "$SKILLS/framer-recon/SKILL.md"
}
