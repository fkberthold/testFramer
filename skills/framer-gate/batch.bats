#!/usr/bin/env bats
# testFramer-0sf: the gate ran one kill check and one suite at a time
# (kill.lock, suite.lock) and merged one bead at a time, and each merge sent
# every waiting bead back through its suite. demo-qs-2 merged about one
# bead per 5 minutes with 60 waiting. Now kill checks run side by side,
# capped by free memory, a test-only bead's suite stands while main gains
# only other test files, and test-only beads merge in batches behind one
# suite, split in halves when it fails.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  D="$BATS_TEST_TMPDIR"
  R="$D/root"
  G="$R/.claude/skills/framer-gate"
  mkdir -p "$G" "$R/.claude/skills/framer-work" "$R/.claude/skills/framer-run" "$R/.framer/logs"
  cp "$BATS_TEST_DIRNAME/precheck.sh" "$BATS_TEST_DIRNAME/gate-log.sh" "$G/"
  cp "$BATS_TEST_DIRNAME/../framer-work/run-log.sh" "$R/.claude/skills/framer-work/"
  cp "$BATS_TEST_DIRNAME/../framer-run/framer.sh" "$D/real-framer.sh"; export REAL_FRAMER="$D/real-framer.sh"
  # framer.sh: merge-batch is the real one. Every other command is logged.
  cat > "$R/.claude/skills/framer-run/framer.sh" <<'SH'
#!/usr/bin/env bash
if [ "$1" = merge-batch ]; then exec bash "$REAL_FRAMER" "$@"; fi
echo "$*" >> "$(git rev-parse --show-toplevel)/framer-calls"
# post-merge starts long jobs in the background, as mutinc.sh is.
if [ "$1" = post-merge ] && [ -n "${LONG_JOB:-}" ]; then setsid nohup sleep "$LONG_JOB" > /dev/null 2>&1 < /dev/null & fi
SH
  P="$G/precheck.sh"
  # The gate's snippets, faked. Each logs its call. kill-check logs when it
  # starts and ends, and holds for KILL_HOLD seconds.
  cat > "$G/SKILL.md" <<'MD'
# framer-gate (fake)

```bash check-tests
echo "check-tests $ID" >> "$ROOT/calls"; echo "tests=0"; echo "ok: harness/unit/test_x.py"
```

```bash check-brief
echo "brief: fine"; echo "check=0"
```

```bash kill-check
echo "start $ID" >> "$ROOT/kills"; sleep "${KILL_HOLD:-0}"; echo "end $ID" >> "$ROOT/kills"; echo "kill=0"
```

```bash dup-check
echo "dup=0"
```

```bash paths
:
```

```bash route
echo "route: auto"; echo "route=${ROUTE_RC:-0}"
```

  ```bash auto-read
  echo auto > "$ROOT/.framer/logs/gate-$ID.depth"; bd update "$ID" --set-metadata read_depth=auto
  ```

   ```bash merge-main
   git -C "$WT" merge -q --no-edit main || { git -C "$WT" merge --abort; echo "CONFLICT: rework conflict with main"; }
   ```

   ```bash gate-suite
   echo "gate-suite $ID" >> "$ROOT/calls"; echo "harness: PASS"; exit 0
   ```

   ```bash remove-worktree
   git -C "$ROOT" worktree remove --force "$WT" && git -C "$ROOT" branch -D "$BR"; rm -f "$ROOT/.framer/logs/gate-$ID.depth"
   ```
MD
  git init -q -b main "$R"
  printf '.framer/\n.claude/\ncalls\nkills\nframer-calls\nharness/results/\n' > "$R/.gitignore"
  mkdir -p "$R/harness/unit" "$R/sut"
  # The suite fails when any test file says BAD, as a bead that breaks the
  # merged main would.
  cat > "$R/harness/run" <<'SH'
#!/usr/bin/env bash
t=$(cd "$(dirname "$0")/.." && pwd)
echo "batch-suite ${FRAMER_BEAD:-main}" >> "$(git -C "$t" rev-parse --path-format=absolute --git-common-dir)/../calls"
if grep -rlq --include="*.py" BAD "$t/harness"; then echo "FAILED harness/unit: a BAD test"; echo "harness: FAIL"; exit 1; fi
echo "harness: PASS, 1 layer"
SH
  chmod +x "$R/harness/run"
  echo 'x = 1' > "$R/sut/x.py"
  git -C "$R" add -A && git -C "$R" commit -qm base
  printf 'BUILD_START=%s\nCHECK_STOP=9999\nUNREAD_CAP=2\n' "$(date +%s)" > "$R/.framer/run.env"
  # Plenty of memory, unless a test says otherwise.
  printf 'MemTotal: 8000000 kB\nMemAvailable: 8000000 kB\n' > "$D/meminfo"
  export PRECHECK_MEMINFO="$D/meminfo" PRECHECK_MEM_POLL=0.2
  fake_bd
}

# A fake bd over one JSON file per bead under $D/bd.
fake_bd() {
  mkdir -p "$D/bin" "$D/bd"
  cat > "$D/bin/bd" <<'SH'
#!/usr/bin/env bash
B=$BD_DIR
case $1 in
  list) jq -s '[.[] | select(.status == "in_progress" and ((.labels // []) | index("awaiting-read")))]' "$B"/*.json ;;
  show) [ -f "$B/$2.json" ] || exit 1; jq -s '.' "$B/$2.json" ;;
  close) jq '.status = "closed"' "$B/$2.json" > "$B/$2.tmp" && mv "$B/$2.tmp" "$B/$2.json"; shift 2; echo "close $*" >> "$B/$(basename "$B").log" ;;
  update)
    id=$2; shift 2; f="$B/$id.json"
    while [ $# -gt 0 ]; do
      case $1 in
        --remove-label) jq --arg l "$2" '.labels -= [$l]' "$f" > "$f.tmp" ;;
        --add-label) jq --arg l "$2" '.labels += [$l]' "$f" > "$f.tmp" ;;
        --status) jq --arg s "$2" '.status = $s' "$f" > "$f.tmp" ;;
        --append-notes) jq --arg n "$2" '.notes = ((.notes // "") + "\n" + $n)' "$f" > "$f.tmp" ;;
        --set-metadata) jq --arg k "${2%%=*}" --arg v "${2#*=}" '.metadata[$k] = $v' "$f" > "$f.tmp" ;;
        *) shift; continue ;;
      esac
      mv "$f.tmp" "$f"; shift 2
    done ;;
esac
SH
  chmod +x "$D/bin/bd"
  export PATH="$D/bin:$PATH" BD_DIR="$D/bd"
}

# bead ID PATH [TEXT]: an awaiting test bead whose branch adds PATH.
bead() {
  local id=$1 path=$2 text=${3:-def test_ok(): assert True}
  jq -n --arg id "$id" '{id: $id, title: ("Test " + $id), status: "in_progress", labels: ["test", "awaiting-read"], priority: 2, created_at: ("2026-01-01T00:00:0" + ($id | ltrimstr("b")) + "Z"), metadata: {}}' > "$D/bd/$id.json"
  git -C "$R" worktree add -q -b "bead/$id" "$R/.framer/wt/$id" main
  mkdir -p "$(dirname "$R/.framer/wt/$id/$path")"
  echo "$text" > "$R/.framer/wt/$id/$path"
  git -C "$R/.framer/wt/$id" add -A && git -C "$R/.framer/wt/$id" commit -qm "$id"
}

st() { jq -r .status "$D/bd/$1.json"; }
merges() { git -C "$R" log main --first-parent --merges --format=%s; }

@test "parallel kill checks: two test-only beads' kill checks run at once in their own worktrees" {
  bead b1 harness/unit/test_a.py
  bead b2 harness/unit/test_b.py
  KILL_HOLD=1 GATE_JOBS=2 run bash "$P" next "$R"
  [ "$status" -eq 0 ]
  # Both started before either ended.
  [ "$(head -2 "$R/kills" | cut -d' ' -f1 | paste -sd' ')" = "start start" ]
  # mem.log shows one let start while another ran.
  grep -q ' take [0-9]* running=1 ' "$R/.framer/logs/mem.log"
}

@test "parallel kill checks: with free memory for one, they take turns" {
  bead b1 harness/unit/test_a.py
  bead b2 harness/unit/test_b.py
  # 1.7 GB free holds one 600 MB check over the 1 GB floor, not two.
  printf 'MemAvailable: 1700000 kB\n' > "$D/meminfo"
  KILL_HOLD=1 GATE_JOBS=2 GATE_CHECK_MB=600 GATE_MEM_FLOOR_MB=1000 run bash "$P" next "$R"
  [ "$status" -eq 0 ]
  [ "$(cut -d' ' -f1 "$R/kills" | paste -sd' ')" = "start end start end" ]
}

@test "parallel kill checks: GATE_HEAVY_JOBS caps them whatever memory says" {
  bead b1 harness/unit/test_a.py
  bead b2 harness/unit/test_b.py
  KILL_HOLD=1 GATE_JOBS=2 GATE_HEAVY_JOBS=1 run bash "$P" next "$R"
  [ "$(cut -d' ' -f1 "$R/kills" | paste -sd' ')" = "start end start end" ]
}

@test "parallel kill checks: a bead that changes shared code holds kill.lock alone" {
  bead b1 harness/support/returns/env.sh 'export X=1'
  bead b2 harness/unit/test_b.py
  KILL_HOLD=1 GATE_JOBS=2 run bash "$P" next "$R"
  [ "$(cut -d' ' -f1 "$R/kills" | paste -sd' ')" = "start end start end" ]
}

@test "no recheck: a test-only bead's suite stands while main gains other test files, and runs again on anything else" {
  bead b1 harness/unit/test_a.py
  bash "$P" suite "$R" b1 > /dev/null
  [ "$(grep -c '^gate-suite b1' "$R/calls")" -eq 1 ]
  # Another bead's test file lands on main.
  mkdir -p "$R/harness/unit/other" && echo 'def test_o(): assert 1' > "$R/harness/unit/other/test_o.py"
  git -C "$R" add -A && git -C "$R" commit -qm "Merge b9: other test"
  run bash "$P" suite "$R" b1 --no-wait
  [ "$status" -eq 0 ]
  [[ ${lines[0]} == *"Main gained only other test files since, so it stands on"* ]]
  [[ $output == *"suite=0"* ]]
  [ "$(grep -c '^gate-suite b1' "$R/calls")" -eq 1 ]
  # A SUT change on main sends it through its suite again.
  echo 'x = 2' > "$R/sut/x.py" && git -C "$R" commit -qam "Merge b8: sut"
  run bash "$P" suite "$R" b1
  [[ ${lines[0]} == "precheck: ran the suite now on main"* ]]
  [ "$(grep -c '^gate-suite b1' "$R/calls")" -eq 2 ]
}

@test "no recheck: a test file of the same name, or a conftest, on main sends it through its suite again" {
  bead b1 harness/unit/a/test_a.py
  bash "$P" suite "$R" b1 > /dev/null
  mkdir -p "$R/harness/unit/z" && echo 'def test_z(): assert 1' > "$R/harness/unit/z/test_a.py"
  git -C "$R" add -A && git -C "$R" commit -qm "Merge b9: same name"
  run bash "$P" suite "$R" b1
  [[ ${lines[0]} == "precheck: ran the suite now on main"* ]]
  echo 'import pytest' > "$R/harness/unit/conftest.py"
  git -C "$R" add -A && git -C "$R" commit -qm "Merge b7: conftest"
  run bash "$P" suite "$R" b1
  [[ ${lines[0]} == "precheck: ran the suite now on main"* ]]
  [ "$(grep -c '^gate-suite b1' "$R/calls")" -eq 3 ]
}

@test "batch: test-only beads merge together behind one suite, each with its own merge commit, close and gate-log entry" {
  bead b1 harness/unit/test_a.py
  bead b2 harness/unit/test_b.py
  bead b3 harness/unit/c/test_c.py
  GATE_JOBS=3 run bash "$P" next "$R"
  [ "$status" -eq 0 ]
  [ "$(merges | sed 's/: .*//' | sort | paste -sd' ')" = "Merge b1 Merge b2 Merge b3" ]
  [ "$(grep -c '^batch-suite batch' "$R/calls")" -eq 1 ]
  for b in b1 b2 b3; do
    [ "$(st "$b")" = closed ]
    [ "$(grep -c "^## T+[0-9]* auto $b\$" "$R/.framer/gate-log.md")" -eq 1 ]
    [ "$(jq -r .metadata.read_depth "$D/bd/$b.json")" = auto ]
    [ "$(jq -r .metadata.merged_minute "$D/bd/$b.json")" = 0 ]
    [ ! -d "$R/.framer/wt/$b" ]
    [ ! -e "$R/.framer/logs/gate-$b.batch" ]
  done
  # One post-merge for the batch, so its jobs start once.
  [ "$(grep -c '^post-merge ' "$R/framer-calls")" -eq 1 ]
  [ "$(grep '^post-merge ' "$R/framer-calls" | tr ' ' '\n' | grep -c '^b[123]$')" -eq 3 ]
  grep -q 'harness/run green: harness: PASS, 1 layer, exit 0, log logs/batch-gate.log' "$R/.framer/gate-log.md"
  # The gate reads each merge once, then nothing.
  run bash "$P" batched "$R"
  [ "$(grep -c '^merged b[123] [0-9a-f]* batch of 3, log .framer/logs/batch-gate.log$' <<<"$output")" -eq 3 ]
  run bash "$P" batched "$R"
  [ -z "$output" ]
  # main's own tree passes.
  "$R/harness/run"
}

@test "batch: a failing batch splits until the bad bead goes back as rework, and main never holds it" {
  bead b1 harness/unit/test_a.py
  bead b2 harness/unit/test_b.py 'def test_b(): assert True  # BAD'
  bead b3 harness/unit/test_c.py
  bead b4 harness/unit/test_d.py
  GATE_JOBS=4 run bash "$P" next "$R"
  [ "$status" -eq 0 ]
  [ "$(merges | sed 's/: .*//' | sort | paste -sd' ')" = "Merge b1 Merge b3 Merge b4" ]
  [ "$(st b2)" = open ]
  jq -e '.labels | index("rework")' "$D/bd/b2.json"
  jq -r .notes "$D/bd/b2.json" | grep -q 'rework by the batch suite: harness/run failed with b2 merged on main, "FAILED harness/unit: a BAD test", log .framer/logs/batch-gate'
  # No commit on main's line ever held the bad test, and main passes.
  ! git -C "$R" log main -p | grep -q BAD
  "$R/harness/run"
  grep -q '^rework b2 ' <(bash "$P" batched "$R")
  grep -q '^split a batch of 4' <(cut -f2 "$R/.framer/logs/batch/report.tsv")
  [ "$(grep -c '^## T+[0-9]* auto' "$R/.framer/gate-log.md")" -eq 3 ]
}

@test "batch: beads whose test files share a name go in separate batches" {
  bead b1 harness/unit/a/test_same.py
  bead b2 harness/unit/b/test_same.py
  GATE_JOBS=2 run bash "$P" next "$R"
  [ "$status" -eq 0 ]
  [ "$(merges | wc -l)" -eq 2 ]
  [ "$(grep -c '^batch-suite batch' "$R/calls")" -eq 2 ]
}

@test "batch: a bead that isn't test-only, or routes live, is left for the session" {
  bead b1 harness/unit/conftest.py 'import pytest'
  bead b2 harness/unit/test_b.py
  bead b3 sut/y.py 'y = 1'
  GATE_JOBS=3 run bash "$P" next "$R"
  [ "$(merges | sed 's/: .*//' | paste -sd' ')" = "Merge b2" ]
  [ "$(st b1)" = in_progress ] && [ "$(st b3)" = in_progress ]
  # ready hands the session the beads the batch leaves.
  run bash "$P" ready "$R" b1
  [ "$output" = b1 ]
  bead b4 harness/unit/test_d.py
  ROUTE_RC=1 bash "$P" next "$R" > /dev/null
  [ "$(st b4)" = in_progress ]
}

@test "batch: ready skips a bead a batch will merge, and the session's suite step yields to a claim" {
  bead b1 harness/unit/test_a.py
  bead b2 sut/y.py 'y = 1'
  bash "$P" checks "$R" b1 > /dev/null && bash "$P" suite "$R" b1 > /dev/null
  bash "$P" checks "$R" b2 > /dev/null
  run bash "$P" ready "$R" b1
  [ "$output" = b2 ]
  : > "$R/.framer/logs/gate-b1.batch"
  run bash "$P" suite "$R" b1 --no-wait
  [ "$status" -eq 3 ]
  [ "$output" = "precheck: b1 is merging in a batch" ]
}

@test "batch: a bead the session already took at its auto-read stays the session's" {
  bead b1 harness/unit/test_a.py
  bash "$P" checks "$R" b1 > /dev/null && bash "$P" suite "$R" b1 > /dev/null
  echo auto > "$R/.framer/logs/gate-b1.depth"
  run bash "$P" batch "$R"
  [ -z "$(merges)" ]
  [ "$(bash "$P" ready "$R" b1)" = b1 ]
}

@test "batch: at the stop nothing lands and each bead is deferred, as merge does" {
  bead b1 harness/unit/test_a.py
  bash "$P" checks "$R" b1 > /dev/null && bash "$P" suite "$R" b1 > /dev/null
  : > "$R/.framer/logs/wrap.started"
  run bash "$P" batch "$R"
  [ -z "$(merges)" ]
  [ "$(st b1)" = deferred ]
  grep -q '^stop b1 not merged, stop reached' <(bash "$P" batched "$R")
}

@test "merge: refuses a bead a batch merged already" {
  bead b1 harness/unit/test_a.py
  bash "$P" checks "$R" b1 > /dev/null && bash "$P" suite "$R" b1 > /dev/null
  bash "$P" batch "$R" > /dev/null
  [ "$(merges | wc -l)" -eq 1 ]
  git -C "$R" branch -f bead/b1 main
  run bash -c 'cd "$1" && bash "$REAL_FRAMER" merge b1 bead/b1' _ "$R"
  [ "$status" -eq 4 ]
  [[ $output == "already merged"* ]]
  [ "$(merges | wc -l)" -eq 1 ]
}

# In the demo-qs-2 replay the batch's post-merge started mutinc.sh, which
# held batch.lock and precheck.lock open through a 12 minute job, and no
# bead was checked or merged meanwhile.
@test "batch: a job post-merge leaves running holds none of the gate's locks" {
  bead b1 harness/unit/test_a.py
  bash "$P" checks "$R" b1 > /dev/null && bash "$P" suite "$R" b1 > /dev/null
  LONG_JOB=20 bash "$P" batch "$R" > /dev/null
  [ "$(merges | wc -l)" -eq 1 ]
  flock -n "$R/.framer/logs/batch.lock" true
  flock -n "$R/.framer/logs/precheck.lock" true
}
