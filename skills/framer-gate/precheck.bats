#!/usr/bin/env bats
# precheck.sh runs the gate's scripted checks and its worktree suite for the
# next awaiting bead while Frank reads one, so that bead's read starts ready
# (testFramer-own.150). The gate runs the same snippets through it, and
# reuses a result while the branch, and for the suite main, haven't moved.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  D="$BATS_TEST_TMPDIR"
  R="$D/root"
  G="$R/.claude/skills/framer-gate"
  mkdir -p "$G" "$R/.framer/logs"
  cp "$BATS_TEST_DIRNAME/precheck.sh" "$G/"
  P="$G/precheck.sh"
  # The gate's snippets, faked. Each logs its call. The suite exits SUITE_RC.
  cat > "$G/SKILL.md" <<'MD'
# framer-gate (fake)

```bash sut-check
echo sut-check >> "$ROOT/calls"; echo "sut=${SUT_RC:-0}"
```

```bash verb-check
echo verb-check >> "$ROOT/calls"; echo "verb=${VERB_RC:-0}"
```

```bash check-tests
echo "check-tests $ID $BR ${WT#$ROOT/}" >> "$ROOT/calls"; [ -z "${SLOW:-}" ] || sleep "$SLOW"; echo "tests=${TESTS_RC:-0}"; echo "ok: harness/unit/test_x.py"
```

```bash check-brief
echo check-brief >> "$ROOT/calls"; echo "brief: fine"; echo "check=0"
```

```bash kill-check
echo kill-check >> "$ROOT/calls"; echo "kill=0"
```

```bash dup-check
echo dup-check >> "$ROOT/calls"; echo "dup=${DUP_RC:-0}"
```

```bash conv-check
echo conv-check >> "$ROOT/calls"; echo "conv=${CONV_RC:-0}"
```

```bash paths
echo paths >> "$ROOT/calls"
```

2. Bring main in.

   ```bash merge-main
   git -C "$WT" merge -q --no-edit main || { git -C "$WT" merge --abort; echo "CONFLICT: rework conflict with main"; }
   ```

3. Suite.

   ```bash gate-suite
   echo gate-suite >> "$ROOT/calls"; echo "PASS unit 1 tests"; exit "${SUITE_RC:-0}"
   ```
MD
  git init -q -b main "$R"
  printf '.framer/\n.claude/\n' > "$R/.gitignore"
  echo base > "$R/f"
  git -C "$R" add -A && git -C "$R" commit -qm base
  echo "BUILD_START=$(date +%s)" > "$R/.framer/run.env"
  git -C "$R" worktree add -q -b bead/b1 "$R/.framer/wt/b1" main
  echo work > "$R/.framer/wt/b1/g"
  git -C "$R/.framer/wt/b1" add g && git -C "$R/.framer/wt/b1" commit -qm work
}

calls() { paste -sd' ' "$R/calls"; }

@test "checks: runs the eight check snippets in order with the gate's names set, and prints what they print" {
  run bash "$P" checks "$R" b1
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "precheck: ran the checks now on bead/b1 $(git -C "$R" rev-parse --short bead/b1)" ]
  [ "${lines[1]}" = "sut=0" ]
  [[ $output == *$'tests=0\nok: harness/unit/test_x.py'* ]]
  [[ $output == *"check=0"* && $output == *"kill=0"* ]]
  [ "$(calls)" = "sut-check verb-check check-tests b1 bead/b1 .framer/wt/b1 check-brief kill-check dup-check conv-check paths" ]
  [ "${lines[2]}" = "verb=0" ]
  [[ $output == *"dup=0"* && $output == *"conv=0"* ]]
}

@test "checks: a second call on the same branch head reuses the result and runs nothing" {
  bash "$P" checks "$R" b1 >/dev/null
  run bash "$P" checks "$R" b1
  [ "$status" -eq 0 ]
  [[ ${lines[0]} == "precheck: from the pre-check at "*" on bead/b1 "* ]]
  [[ $output == *"tests=0"* && $output == *"kill=0"* ]]
  [ "$(grep -c check-tests "$R/calls")" -eq 1 ]
}

@test "checks: a rework's new commit makes the result stale, so they run again" {
  bash "$P" checks "$R" b1 >/dev/null
  echo again >> "$R/.framer/wt/b1/g"
  git -C "$R/.framer/wt/b1" commit -qam rework
  run bash "$P" checks "$R" b1
  [[ ${lines[0]} == "precheck: ran the checks now"* ]]
  [ "$(grep -c check-tests "$R/calls")" -eq 2 ]
}

@test "suite: merges main in and runs the suite, then reuses it while main stays put, and reruns when main moves" {
  run bash "$P" suite "$R" b1
  [ "$status" -eq 0 ]
  [[ $output == *"PASS unit 1 tests"* ]]
  [[ $output == *"suite=0"* ]]
  git -C "$R" merge-base --is-ancestor main bead/b1
  run bash "$P" suite "$R" b1
  [[ ${lines[0]} == "precheck: suite from the pre-check at "*" on main $(git -C "$R" rev-parse --short main)" ]]
  [ "$(grep -c gate-suite "$R/calls")" -eq 1 ]
  # Another merge lands on main.
  echo more >> "$R/f" && git -C "$R" commit -qam "Merge b0: other"
  run bash "$P" suite "$R" b1
  [[ ${lines[0]} == "precheck: ran the suite now on main $(git -C "$R" rev-parse --short main)"* ]]
  [ "$(grep -c gate-suite "$R/calls")" -eq 2 ]
  git -C "$R" merge-base --is-ancestor main bead/b1
}

@test "suite: a failing suite's result is kept like a passing one, with its exit code" {
  SUITE_RC=1 run bash "$P" suite "$R" b1
  [[ $output == *"suite=1"* ]]
  run bash "$P" suite "$R" b1
  [[ $output == *"suite=1"* ]]
  [ "$(grep -c gate-suite "$R/calls")" -eq 1 ]
}

@test "suite: a conflict with main prints the gate's CONFLICT line and runs no suite" {
  echo main-side > "$R/g" && git -C "$R" add g && git -C "$R" commit -qm "main g"
  run bash "$P" suite "$R" b1
  [[ $output == *"CONFLICT: rework conflict with main"* ]]
  ! grep -q gate-suite "$R/calls"
}

@test "checks: the merge the suite step made keeps the checks current" {
  bash "$P" checks "$R" b1 >/dev/null
  echo more >> "$R/f" && git -C "$R" commit -qam "main moves"
  bash "$P" suite "$R" b1 >/dev/null
  run bash "$P" checks "$R" b1
  [[ ${lines[0]} == "precheck: from the pre-check"* ]]
  [ "$(grep -c check-tests "$R/calls")" -eq 1 ]
}

@test "checks: a call waits for a pre-check of the same bead that is running, then reuses it" {
  SLOW=2 bash "$P" checks "$R" b1 >/dev/null &
  bg=$!
  sleep 0.5
  run bash "$P" checks "$R" b1
  wait "$bg"
  [[ ${lines[0]} == "precheck: from the pre-check"* ]]
  [ "$(grep -c check-tests "$R/calls")" -eq 1 ]
}

# A fake bd that lists awaiting beads, b2 a capability, b3 shown live.
fake_bd() {
  mkdir -p "$D/bin"
  cat > "$D/bin/bd" <<'SH'
#!/usr/bin/env bash
echo '[{"id":"b1","labels":["test","awaiting-read"],"priority":2,"created_at":"2026-01-01T00:00:01Z"},
{"id":"b2","labels":["capability","awaiting-read"],"priority":1,"created_at":"2026-01-01T00:00:02Z"},
{"id":"b3","labels":["test","awaiting-read"],"priority":2,"created_at":"2026-01-01T00:00:00Z"},
{"id":"b4","labels":["test"],"priority":2,"created_at":"2026-01-01T00:00:00Z"}]'
SH
  chmod +x "$D/bin/bd"
  export PATH="$D/bin:$PATH"
  for b in b2 b3; do
    git -C "$R" worktree add -q -b "bead/$b" "$R/.framer/wt/$b" main
    echo "$b" > "$R/.framer/wt/$b/$b" && git -C "$R/.framer/wt/$b" add "$b" && git -C "$R/.framer/wt/$b" commit -qm "$b"
  done
  date +%s > "$R/.framer/logs/gate-b3.start"
}

@test "next: pre-checks each awaiting bead in the gate's order, skipping the one shown live" {
  fake_bd
  GATE_JOBS=1 run bash "$P" next "$R"
  [ "$status" -eq 0 ]
  [ "$(grep '^check-tests' "$R/calls" | cut -d' ' -f2 | paste -sd' ')" = "b2 b1" ]
  [ "$(grep -c gate-suite "$R/calls")" -eq 2 ]
  # Everything is current, so a second pass runs nothing.
  run bash "$P" next "$R"
  [ "$(grep -c '^check-tests' "$R/calls")" -eq 2 ]
}

@test "next: a bead reworked after it was shown live is pre-checked again" {
  fake_bd
  touch -d '-1 hour' "$R/.framer/logs/gate-b3.start"
  GATE_JOBS=1 run bash "$P" next "$R"
  [ "$(grep '^check-tests' "$R/calls" | cut -d' ' -f2 | paste -sd' ')" = "b2 b3 b1" ]
}

@test "next: a bead whose suite went stale while it ran is taken again, with no lock held over" {
  fake_bd
  # main moves once while b2's suite runs, so the next round takes b2 again.
  cat >> "$G/SKILL.md" <<'MD'

```bash gate-suite-moves
MD
  sed -i 's|echo gate-suite >> "$ROOT/calls"; echo "PASS unit 1 tests"|echo gate-suite >> "$ROOT/calls"; if [ ! -e "$ROOT/moved" ]; then touch "$ROOT/moved"; echo m >> "$ROOT/f"; git -C "$ROOT" commit -qam move; fi; echo "PASS unit 1 tests"|' "$G/SKILL.md"
  PRECHECK_WAIT=30 run timeout 20 bash "$P" next "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"every awaiting bead is current"* ]]
  # b2 ran its suite twice, its checks once.
  [ "$(grep -c '^check-tests b2' "$R/calls")" -eq 1 ]
  [ "$(grep -c gate-suite "$R/calls")" -ge 3 ]
}

@test "next: a bead its checks send back gets no suite run" {
  fake_bd
  TESTS_RC=1 run bash "$P" next "$R"
  [ "$status" -eq 0 ]
  ! grep -q gate-suite "$R/calls"
}

@test "next: a bead the duplicate check sends back gets no suite run either" {
  fake_bd
  DUP_RC=1 run bash "$P" next "$R"
  [ "$status" -eq 0 ]
  grep -q dup-check "$R/calls"
  ! grep -q gate-suite "$R/calls"
}

@test "next: a bead the conventions check sends back gets no suite run, and a 2 doesn't stop it (testFramer-6w8.15)" {
  fake_bd
  CONV_RC=1 run bash "$P" next "$R"
  [ "$status" -eq 0 ]
  grep -q conv-check "$R/calls"
  ! grep -q gate-suite "$R/calls"
  grep -qx conv=1 "$R/.framer/logs/gate-b1.pre"
  echo again >> "$R/.framer/wt/b1/g"
  git -C "$R/.framer/wt/b1" commit -qam rework
  CONV_RC=2 run bash "$P" next "$R"
  grep -q gate-suite "$R/calls"
}

@test "next: a bead the SUT check sends back gets no suite run, and the result keeps every key (testFramer-6w8.23)" {
  fake_bd
  SUT_RC=1 run bash "$P" next "$R"
  [ "$status" -eq 0 ]
  grep -q sut-check "$R/calls"
  ! grep -q gate-suite "$R/calls"
  grep -qx sut=1 "$R/.framer/logs/gate-b1.pre"
  grep -qx conv=0 "$R/.framer/logs/gate-b1.pre"
  grep -q '^route=' "$R/.framer/logs/gate-b1.pre"
  # A rework that leaves sut/ alone gets its suite.
  echo again >> "$R/.framer/wt/b1/g"
  git -C "$R/.framer/wt/b1" commit -qam rework
  run bash "$P" next "$R"
  grep -q gate-suite "$R/calls"
  grep -qx sut=0 "$R/.framer/logs/gate-b1.pre"
}

@test "next: a bead the verb check sends back gets no suite run (testFramer-2fw.7)" {
  fake_bd
  VERB_RC=1 run bash "$P" next "$R"
  [ "$status" -eq 0 ]
  grep -q verb-check "$R/calls"
  ! grep -q gate-suite "$R/calls"
  grep -qx verb=1 "$R/.framer/logs/gate-b1.pre"
  # A rework that calls the verb instead gets its suite.
  echo again >> "$R/.framer/wt/b1/g"
  git -C "$R/.framer/wt/b1" commit -qam rework
  run bash "$P" next "$R"
  grep -q gate-suite "$R/calls"
  grep -qx verb=0 "$R/.framer/logs/gate-b1.pre"
}

@test "next: a second pre-checker exits at once while one runs" {
  fake_bd
  SLOW=2 bash "$P" next "$R" >/dev/null &
  bg=$!
  sleep 0.5
  run bash "$P" next "$R"
  wait "$bg"
  [[ $output == *"one is running"* ]]
}

# testFramer-own.210: run 11's session ran 3 beads' checks one after another
# in its own turn, and workers sat at 0 of 3 for 8 minutes. Checks for
# awaiting beads run at once, in the background, and the gate takes only a
# bead whose checks are done.

# until_file <file> [tenths]: waits for a file, at most 10 s by default.
until_file() {
  local n=${2:-100}
  for _ in $(seq "$n"); do [[ -e $1 ]] && return 0; sleep 0.1; done
  return 1
}

# until_free <lock>: waits up to 10 s until no one holds the lock.
until_free() {
  for _ in $(seq 100); do flock -n "$1" true && return 0; sleep 0.1; done
  return 1
}

@test "next: runs two beads' checks at once" {
  fake_bd
  # Each bead's check-tests waits for the other's to start, capped at 5 s.
  # Run one at a time, the first would time out and log "alone".
  sed -i 's|echo "check-tests $ID $BR ${WT#$ROOT/}" >> "$ROOT/calls";|echo "check-tests $ID $BR ${WT#$ROOT/}" >> "$ROOT/calls"; touch "$ROOT/started-$ID"; o=b1; [ "$ID" = b1 ] \&\& o=b2; n=0; until [ -e "$ROOT/started-$o" ] \|\| [ $n -ge 50 ]; do sleep 0.1; n=$((n+1)); done; [ -e "$ROOT/started-$o" ] \|\| echo "alone $ID" >> "$ROOT/calls";|' "$G/SKILL.md"
  run bash "$P" next "$R"
  [ "$status" -eq 0 ]
  [ "$(grep -c '^check-tests' "$R/calls")" -eq 2 ]
  [ -z "$(grep '^alone' "$R/calls")" ]
  [ "$(grep -c gate-suite "$R/calls")" -eq 2 ]
}

@test "next: a suite waits for suite.lock, held by another bead's suite" {
  fake_bd
  : > "$R/.framer/logs/suite.lock"
  flock "$R/.framer/logs/suite.lock" bash -c 'until [ -e "$0/release" ]; do sleep 0.1; done' "$D" &
  holder=$!
  bash "$P" next "$R" > "$D/next.out" 2>&1 &
  nx=$!
  # Both beads' checks finish, and neither suite starts while the lock is held.
  for _ in $(seq 100); do [ "$(grep -c '^paths' "$R/calls" 2>/dev/null)" -ge 2 ] && break; sleep 0.1; done
  [ "$(grep -c '^paths' "$R/calls")" -eq 2 ]
  [ -z "$(grep gate-suite "$R/calls")" ]
  # While a suite waits, its want file tells a mutation batch to yield (testFramer-lag).
  for _ in $(seq 50); do compgen -G "$R/.framer/logs/suite.want.*" >/dev/null && break; sleep 0.1; done
  compgen -G "$R/.framer/logs/suite.want.*" >/dev/null
  touch "$D/release"
  wait "$holder"
  wait "$nx"
  [ "$(grep -c gate-suite "$R/calls")" -eq 2 ]
  ! compgen -G "$R/.framer/logs/suite.want.*" >/dev/null
}

@test "checks --no-wait: starts the checks in the background and returns 3, then prints the result once they're done" {
  run bash "$P" checks "$R" b1 --no-wait
  [ "$status" -eq 3 ]
  [[ $output == "precheck: b1's checks are running in the background"* ]]
  until_file "$R/.framer/logs/gate-b1.pre"
  until_free "$R/.framer/logs/precheck-b1.suite.lock"
  until_free "$R/.framer/logs/precheck-b1.lock"
  run bash "$P" checks "$R" b1 --no-wait
  [ "$status" -eq 0 ]
  [[ ${lines[0]} == "precheck: from the pre-check at "* ]]
  [[ $output == *"tests=0"* ]]
  [ "$(grep -c '^check-tests' "$R/calls")" -eq 1 ]
}

@test "suite --no-wait: a stale suite starts in the background and returns 3" {
  bash "$P" checks "$R" b1 >/dev/null
  run bash "$P" suite "$R" b1 --no-wait
  [ "$status" -eq 3 ]
  for _ in $(seq 100); do grep -q '^suited=.' "$R/.framer/logs/gate-b1.pre" && break; sleep 0.1; done
  until_free "$R/.framer/logs/precheck-b1.suite.lock"
  run bash "$P" suite "$R" b1 --no-wait
  [ "$status" -eq 0 ]
  [[ $output == *"suite=0"* ]]
  [ "$(grep -c gate-suite "$R/calls")" -eq 1 ]
}

@test "ready: takes another bead whose checks are done, and an accepted bead whose suite ran first" {
  fake_bd
  bash "$P" checks "$R" b1 >/dev/null
  run bash "$P" ready "$R" b2
  [ "$status" -eq 0 ]
  [ "$output" = b1 ]
  bash "$P" checks "$R" b2 >/dev/null
  [ "$(bash "$P" ready "$R" b2)" = b2 ]
  bash "$P" suite "$R" b1 >/dev/null
  touch "$R/.framer/logs/gate-b1.accepted"
  [ "$(bash "$P" ready "$R" b2)" = b1 ]
}

@test "ready: with no bead's checks done, it starts them in the background and says which run" {
  fake_bd
  run bash "$P" ready "$R" b2
  [ "$status" -eq 3 ]
  [ "$output" = "running b2 b3 b1" ]
  # The background pre-check takes b2 and b1, not b3, which Frank reads live.
  until_file "$R/.framer/logs/gate-b1.pre"
  until_file "$R/.framer/logs/gate-b2.pre"
  until_free "$R/.framer/logs/precheck.lock"
  [ "$(grep '^check-tests' "$R/calls" | cut -d' ' -f2 | sort | paste -sd' ')" = "b1 b2" ]
}

@test "wait: returns when a bead's result lands, and at its cap otherwise" {
  run timeout 10 bash "$P" wait "$R" 1
  [ "$status" -eq 0 ]
  [ "$output" = "precheck: nothing new in 1 s" ]
  bash "$P" wait "$R" 20 > "$D/wait.out" &
  w=$!
  bash "$P" checks "$R" b1 >/dev/null
  wait "$w"
  [ "$(cat "$D/wait.out")" = "precheck: b1 ready" ]
}
