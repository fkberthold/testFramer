#!/usr/bin/env bats
# The verb contract (testFramer-2fw.1): one script a verb, each parsing its
# call the one way VERBS.md gives it, and exiting 2 with `not measured:
# <why>` when it has no body. Three JS smoke runs broke on scripts agents
# wrote at run time, with 4 mutant id schemes and 3 kind maps among them
# (handoffs/evidence-2026-12-11/inv-b-run-time-scripts.md).

setup() {
  V="$BATS_TEST_DIRNAME"
  VS="$V/verbs.sh"
  R="$BATS_TEST_TMPDIR/run"
  SD="$R/.framer/scripts"
  mkdir -p "$R/.claude/skills"
  cp -r "$V" "$R/.claude/skills/framer-verbs"
  unset ROOT FRAMER_VERBS VERB_SCRIPT HARNESS_JUNIT
}

# Put the lines on stdin in place of SCRIPT's no-body line.
set_body() {
  local b="$BATS_TEST_TMPDIR/body.$$"
  cat > "$b"
  awk -v b="$b" '/^  verb_not_measured "no body for / { while ((getline l < b) > 0) print l; next } { print }' "$1" > "$1.new"
  mv "$1.new" "$1" && chmod +x "$1"
}

# A valid call for each verb.
valid_call() {
  case $1 in
    install-deps) echo "sut --harness --extra true --out $BATS_TEST_TMPDIR/o" ;;
    start-sut) echo "--check" ;;
    run-suite) echo "sut --files a.js b.js --slow" ;;
    cover-suite) echo "sut --harness --out $BATS_TEST_TMPDIR/o" ;;
    cover-test) echo "harness/unit/a-test.js adds $BATS_TEST_TMPDIR/o.json" ;;
    run-layer) echo "unit --ids ids.txt" ;;
    lint-files) echo "--format a.js" ;;
    list-mutants) echo "copy targets.txt --until 2000000000" ;;
    mutate) echo "copy --tests harness m1 m2" ;;
    apply-mutant) echo "m1 lib/a.js tree" ;;
    invoke-sut) echo "--cli --help --log one" ;;
    read-contracts) echo "lib/a.js" ;;
  esac
}

@test "VERBS.md, lib.sh and the templates name the same twelve verbs" {
  run bash "$VS" list
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 12 ]
  table=$(sed -n 's/^| \([a-z-]*\) | `.*/\1/p' "$V/VERBS.md")
  [ "$table" = "$output" ]
  for v in "${lines[@]}"; do
    [ -x "$V/templates/$v" ]
    grep -q "^# framer verb: $v\$" "$V/templates/$v"
    # The call line in VERBS.md is the one lib.sh parses by.
    call=$(bash "$VS" call "$v")
    grep -qF "| $v | \`$(sed 's/|/\\|/g' <<<"$call")\`" "$V/VERBS.md"
  done
  [ "$(ls "$V/templates" | wc -l)" -eq 12 ]
}

@test "the templates differ only in their verb and its call" {
  for t in "$V"/templates/*; do
    v=$(basename "$t")
    sed -e "s/$v/VERB/g" -e '/^# call:/d' -e '/^# call and runs verb_body/d' "$t" > "$BATS_TEST_TMPDIR/$v.norm"
  done
  for f in "$BATS_TEST_TMPDIR"/*.norm; do
    run diff "$BATS_TEST_TMPDIR/cover-test.norm" "$f"
    [ "$status" -eq 0 ]
  done
}

@test "each template parses a valid call and says it has no body, exit 2" {
  for v in $(bash "$VS" list); do
    # shellcheck disable=SC2046
    run "$V/templates/$v" $(valid_call "$v")
    [ "$status" -eq 2 ] || { echo "$v: $output"; false; }
    [ "$output" = "not measured: no body for $v on this repo" ]
  done
}

@test "a bad call exits 64 with the verb's call line, never 2" {
  for v in $(bash "$VS" list); do
    run "$V/templates/$v" --no-such-flag
    [ "$status" -eq 64 ] || { echo "$v: $status $output"; false; }
    [[ $output == "usage: $v "* ]]
  done
  run "$V/templates/run-suite" sut --ids ids.txt --files a.js
  [ "$status" -eq 64 ]
  [[ $output == *"--ids or --files, not both"* ]]
  run "$V/templates/mutate" copy --preflight --results
  [ "$status" -eq 64 ]
  run "$V/templates/mutate" copy
  [ "$status" -eq 64 ]
  [[ $output == *"no mutant id"* ]]
  run "$V/templates/list-mutants" copy t.txt --until soon
  [ "$status" -eq 64 ]
  run "$V/templates/cover-test" a b
  [ "$status" -eq 64 ]
  run "$V/templates/invoke-sut" --cli a --call b
  [ "$status" -eq 64 ]
}

@test "mutate takes --preflight or --results without ids, and a run takes ids" {
  run "$V/templates/mutate" copy --preflight
  [ "$status" -eq 2 ]
  run "$V/templates/mutate" copy --results
  [ "$status" -eq 2 ]
}

# testFramer-2fw.14: the kill check runs a mutant against chosen tests
# through mutate when apply-mutant can't exist, as for PIT.
@test "mutate's --test-ids reaches the body as V_TEST_IDS, needs a file, and --results takes none" {
  bash "$VS" new mutate "$SD"
  set_body "$SD/mutate" <<'EOF2'
  printf '%s\n' "${V_TEST_IDS:-none}" "$V_MODE" "${V_MUTANTS[*]}"
EOF2
  run "$SD/mutate" copy --tests harness --test-ids ids.txt m1 m2
  [ "$status" -eq 0 ]
  [ "$output" = $'ids.txt\nrun\nm1 m2' ]
  run "$SD/mutate" copy --tests harness m1
  [ "${lines[0]}" = none ]
  run "$SD/mutate" copy --test-ids ids.txt --preflight
  [ "$status" -eq 0 ]
  [ "${lines[1]}" = preflight ]
  run "$SD/mutate" copy --test-ids
  [ "$status" -eq 64 ]
  [[ $output == *"--test-ids needs a value"* ]]
  run "$SD/mutate" copy --results --test-ids ids.txt
  [ "$status" -eq 64 ]
  [[ $output == *"--results runs no test, so no --test-ids"* ]]
}

@test "a mutate body that never reads V_TEST_IDS is not measured for --test-ids, so it can't call another test's kill a kill" {
  bash "$VS" new mutate "$SD"
  set_body "$SD/mutate" <<'EOF2'
  for m in "${V_MUTANTS[@]}"; do printf '%s\tkilled\n' "$m"; done
EOF2
  run "$SD/mutate" copy --tests harness m1
  [ "$status" -eq 0 ]
  [ "$output" = $'m1\tkilled' ]
  run "$SD/mutate" copy --tests harness --test-ids ids.txt m1
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: this mutate body can't run mutants against chosen tests (--test-ids)" ]
  # The shipped bodies don't narrow either. Each says so before it runs.
  for b in "$V"/mutate/*.sh; do
    run bash "$b" "$BATS_TEST_TMPDIR/nocopy" --tests harness --test-ids ids.txt m1
    [ "$status" -eq 2 ] || { echo "$b: $status $output"; false; }
    [ "$output" = "not measured: this mutate body can't run mutants against chosen tests (--test-ids)" ]
  done
}

@test "kill-mode: apply when kill-apply gives a command, mutate when apply-mutant is missing and mutate present, else none" {
  run bash "$VS" kill-mode "$R"
  [ "$status" -eq 0 ]
  [ "$output" = none ]
  mkdir -p "$R/.framer"
  echo 'python3 apply.py "$MUTANT"' > "$R/.framer/kill-apply"
  run bash "$VS" kill-mode "$R"
  [ "$output" = apply ]
  # A lane that wrote apply-mutant missing and mutate present, as for PIT.
  bash "$VS" missing apply-mutant "$SD" "PIT mutates bytecode, so no source edit puts a mutant in a file"
  bash "$VS" new mutate "$SD"
  bash "$VS" manifest mutate "$SD" status=present tool=pit body=written
  bash "$VS" index "$SD"
  run bash "$VS" kill-mode "$R"
  [ "$output" = mutate ]
  # mutate missing too: none, whatever the old file says.
  bash "$VS" missing mutate "$SD" "no PIT"
  bash "$VS" index "$SD"
  run bash "$VS" kill-mode "$R"
  [ "$output" = none ]
  # apply-mutant present: apply, with mutate present beside it.
  bash "$VS" manifest mutate "$SD" status=present tool=pit body=written
  bash "$VS" new apply-mutant "$SD"
  bash "$VS" manifest apply-mutant "$SD" status=present tool=pit body=written
  bash "$VS" index "$SD"
  run bash "$VS" kill-mode "$R"
  [ "$output" = apply ]
  run bash "$VS" kill-mode
  [ "$status" -eq 64 ]
}

@test "a body sees the parsed call in V_ variables, and ROOT from its place" {
  bash "$VS" new mutate "$SD"
  sed -i 's|^  verb_not_measured "no body for mutate.*|  printf "%s\\n" "$ROOT" "$V_COPY" "$V_TESTS" "$V_MODE" "${V_MUTANTS[*]}"|' "$SD/mutate"
  run "$SD/mutate" copy --tests harness a#1:2:k:0 b#3:4:k:1
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "$R" ]
  [ "${lines[1]}" = copy ]
  [ "${lines[2]}" = harness ]
  [ "${lines[3]}" = run ]
  [ "${lines[4]}" = "a#1:2:k:0 b#3:4:k:1" ]
  # A caller's ROOT wins.
  ROOT=/elsewhere run "$SD/mutate" copy x
  [ "${lines[0]}" = /elsewhere ]
}

@test "the verb's .env loads before its body" {
  bash "$VS" new read-contracts "$SD"
  sed -i 's|^  verb_not_measured "no body for read-contracts.*|  echo "$TOOL_CMD $V_PATH"|' "$SD/read-contracts"
  echo 'TOOL_CMD="jsdoc -X"' > "$SD/read-contracts.env"
  run "$SD/read-contracts" lib/a.js
  [ "$status" -eq 0 ]
  [ "$output" = "jsdoc -X lib/a.js" ]
}

@test "missing writes a script that says why, quotes and dollars kept, and its manifest" {
  run bash "$VS" missing invoke-sut "$SD" 'no CLI, "service" or $HOME`x` here'
  [ "$status" -eq 0 ]
  run "$SD/invoke-sut" --cli x
  [ "$status" -eq 2 ]
  [ "$output" = 'not measured: no CLI, "service" or $HOME`x` here' ]
  grep -q '^# body: missing$' "$SD/invoke-sut"
  grep -q '^status: missing$' "$SD/invoke-sut.manifest"
  grep -qF 'why: no CLI, "service" or $HOME`x` here' "$SD/invoke-sut.manifest"
  # A bad call is still a bad call.
  run "$SD/invoke-sut"
  [ "$status" -eq 64 ]
}

@test "ship writes a wrapper that runs the rig's body with this repo's settings" {
  B="$R/.claude/skills/framer-verbs"/cover-test
  mkdir -p "$B"
  cat > "$B/faketool.sh" <<'EOF'
#!/usr/bin/env bash
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$here/../lib.sh"
verb_body() { echo "body $FAKE_FLAG $V_TEST_FILE $V_TEST_NAME $V_OUT"; }
verb_main cover-test "$@"
EOF
  run bash "$VS" ship cover-test nosuchtool "$SD"
  [ "$status" -eq 1 ]
  [[ $output == *"ships no cover-test body for nosuchtool"* ]]
  FRAMER_VERBS="$R/.claude/skills/framer-verbs" run bash "$VS" ship cover-test faketool "$SD"
  # ship looks in the rig beside verbs.sh, which has no faketool body.
  [ "$status" -eq 1 ]
  run bash "$R/.claude/skills/framer-verbs/verbs.sh" ship cover-test faketool "$SD"
  [ "$status" -eq 0 ]
  echo 'FAKE_FLAG=--lcov' > "$SD/cover-test.env"
  run "$SD/cover-test" harness/a-test.js "adds two" out.json
  [ "$status" -eq 0 ]
  [ "$output" = "body --lcov harness/a-test.js adds two out.json" ]
  grep -q '^# body: shipped cover-test/faketool.sh$' "$SD/cover-test"
  # The body gone: not measured, never a shell error.
  rm "$B/faketool.sh"
  run "$SD/cover-test" a b c
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: the shipped body cover-test/faketool.sh is missing" ]
}

@test "self-test runs the .proof call and judges it by the verb's rule" {
  bash "$VS" new cover-test "$SD"
  run "$SD/cover-test" --self-test
  [ "$status" -eq 1 ]
  [[ $output == "proof: fail no proof call"* ]]
  # A body with no body fails its proof with the reason.
  printf '%s\n' harness/unit/a-test.js 'adds two' "$BATS_TEST_TMPDIR/c.json" > "$SD/cover-test.proof"
  run "$SD/cover-test" --self-test
  [ "$status" -eq 1 ]
  [ "$output" = "proof: fail not measured: no body for cover-test on this repo" ]
  # A report that names no sut/ file fails.
  sed -i 's|^  verb_not_measured "no body for cover-test.*|  echo "{\\"lib/a.js\\": 1}" > "$V_OUT"|' "$SD/cover-test"
  run "$SD/cover-test" --self-test
  [ "$status" -eq 1 ]
  [[ $output == *"names no sut/ file"* ]]
  sed -i 's|lib/a.js|sut/lib/a.js|' "$SD/cover-test"
  run "$SD/cover-test" --self-test
  [ "$status" -eq 0 ]
  [ "$output" = 'proof: pass harness/unit/a-test.js "adds two" named a sut/ file' ]
}

@test "list-mutants' proof wants five fields a catalog row" {
  bash "$VS" new list-mutants "$SD"
  set_body "$SD/list-mutants" <<'EOF'
  mkdir -p "$V_OUT"; printf 'a#1:1:k:0\tsut/a.js\t1\tlogic\t&& to ||\n' > "$V_OUT/catalog.tsv"
EOF
  printf '%s\n' copy targets.txt --until 2000000000 --out "$BATS_TEST_TMPDIR/m" > "$SD/list-mutants.proof"
  run "$SD/list-mutants" --self-test
  [ "$status" -eq 0 ]
  [ "$output" = "proof: pass 1 mutants" ]
  sed -i 's/\\tlogic//' "$SD/list-mutants"
  run "$SD/list-mutants" --self-test
  [ "$status" -eq 1 ]
  [ "$output" = "proof: fail a catalog row without five fields" ]
}

@test "apply-mutant's proof wants the file changed, then restores it from git" {
  T="$BATS_TEST_TMPDIR/tree"
  mkdir -p "$T/lib"
  git -C "$T" init -q
  echo 'a && b' > "$T/lib/a.js"
  git -C "$T" add . && git -C "$T" -c user.email=t@t -c user.name=t commit -qm one
  bash "$VS" new apply-mutant "$SD"
  set_body "$SD/apply-mutant" <<'EOF'
  sed -i 's/&&/||/' "$V_TREE/$V_MUTANT_FILE"
EOF
  printf '%s\n' 'lib/a.js#1:3:logic:0' lib/a.js "$T" > "$SD/apply-mutant.proof"
  run "$SD/apply-mutant" --self-test
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ $output == "proof: pass lib/a.js#1:3:logic:0 changed lib/a.js, restored" ]]
  [ "$(cat "$T/lib/a.js")" = 'a && b' ]
  # A body that changes nothing fails.
  sed -i 's|^  sed -i .*|  true|' "$SD/apply-mutant"
  run "$SD/apply-mutant" --self-test
  [ "$status" -eq 1 ]
  [[ $output == *"lib/a.js is unchanged"* ]]
}

@test "index and check agree, and check names a script and manifest that don't" {
  bash "$VS" new cover-test "$SD"
  bash "$VS" manifest cover-test "$SD" status=present tool=node body=written
  for v in $(bash "$VS" list); do
    [ -f "$SD/$v.manifest" ] || bash "$VS" missing "$v" "$SD" "not in this test"
  done
  run bash "$VS" check "$SD"
  [ "$status" -eq 1 ]
  [[ $output == *"no INDEX.md"* ]]
  bash "$VS" index "$SD"
  grep -q '^| cover-test | present | `.framer/scripts/cover-test TEST_FILE TEST_NAME OUT` | node | - |$' "$SD/INDEX.md"
  grep -q '^| mutate | missing | .* | - | not in this test |$' "$SD/INDEX.md"
  run bash "$VS" check "$SD"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  # A missing script whose manifest says present.
  bash "$VS" manifest mutate "$SD" status=present tool=strykerjs
  run bash "$VS" check "$SD"
  [ "$status" -eq 1 ]
  [[ $output == *"mutate: the manifest says present, the script says missing"* ]]
  [[ $output == *"mutate: INDEX.md disagrees with the manifest"* ]]
}

@test "manifest keeps one line a key and refuses a status that isn't one" {
  run bash "$VS" manifest mutate "$SD" status=maybe
  [ "$status" -eq 64 ]
  run bash "$VS" manifest mutate "$SD" status=present "proof-result=pass
two lines"
  [ "$status" -eq 0 ]
  [ "$(grep -c '' "$SD/mutate.manifest")" -eq 3 ]
  grep -q '^proof-result: pass two lines$' "$SD/mutate.manifest"
}

@test "path: 0 present, 1 no scripts or not written yet, 2 missing with the why" {
  run bash "$VS" path "$R" cover-test
  [ "$status" -eq 1 ]
  [ -z "$output" ]
  bash "$VS" new cover-test "$SD"
  bash "$VS" manifest cover-test "$SD" status=present tool=node
  bash "$VS" missing mutate "$SD" "StrykerJS didn't install"
  bash "$VS" index "$SD"
  run bash "$VS" path "$R" cover-test
  [ "$status" -eq 0 ]
  [ "$output" = "$SD/cover-test" ]
  run bash "$VS" path "$R" mutate
  [ "$status" -eq 2 ]
  [[ $output == *"not measured: StrykerJS didn't install"* ]]
  # Written by nobody yet: the caller keeps its old way.
  run bash "$VS" path "$R" run-layer
  [ "$status" -eq 1 ]
  [ -z "$output" ]
  run bash "$VS" path "$R" kill-apply
  [ "$status" -eq 64 ]
}

@test "cmd: a present verb's call, the old file when no verb was written, none, or missing" {
  # No scripts, no old file.
  run bash "$VS" cmd "$R" cover-run
  [ "$status" -eq 1 ]
  # The old run-written files, as before the verbs.
  mkdir -p "$R/.framer"
  echo 'pytest --cov "$ROOT/$TEST_FILE::$TEST_NAME"' > "$R/.framer/cover-run"
  echo 'python3 apply.py "$MUTANT"' > "$R/.framer/kill-apply"
  run bash "$VS" cmd "$R" cover-run
  [ "$status" -eq 0 ]
  [ "$output" = 'pytest --cov "$ROOT/$TEST_FILE::$TEST_NAME"' ]
  run bash "$VS" cmd "$R" kill-apply
  [ "$output" = 'python3 apply.py "$MUTANT"' ]
  # No kill-restore beside a kill-apply undoes nothing, as the callers read it.
  run bash "$VS" cmd "$R" kill-restore
  [ "$status" -eq 0 ]
  [ "$output" = true ]
  # Scripts with neither verb written: still the old files.
  bash "$VS" new read-contracts "$SD"
  bash "$VS" manifest read-contracts "$SD" status=present
  bash "$VS" index "$SD"
  run bash "$VS" cmd "$R" cover-run
  [ "$output" = 'pytest --cov "$ROOT/$TEST_FILE::$TEST_NAME"' ]
  # A shipped cover-test whose body reports lcov: the call says so, for
  # trace.sh covers' extension.
  B="$R/.claude/skills/framer-verbs"/cover-test
  mkdir -p "$B"
  printf '#!/usr/bin/env bash\n# report: lcov\n' > "$B/node.sh"
  bash "$R/.claude/skills/framer-verbs/verbs.sh" ship cover-test node "$SD"
  bash "$VS" manifest cover-test "$SD" status=present tool=node
  bash "$VS" index "$SD"
  run bash "$VS" cmd "$R" cover-run
  [ "$status" -eq 0 ]
  [ "$output" = '"$ROOT/.framer/scripts/cover-test" "$TEST_FILE" "$TEST_NAME" "$OUT" # report: lcov' ]
  # A written apply-mutant: its call, and the trace restores its own tree.
  bash "$VS" new apply-mutant "$SD"
  bash "$VS" manifest apply-mutant "$SD" status=present tool=strykerjs
  bash "$VS" index "$SD"
  run bash "$VS" cmd "$R" kill-apply
  [ "$output" = '"$ROOT/.framer/scripts/apply-mutant" "$MUTANT" "$MUTANT_FILE" "$TREE"' ]
  run bash "$VS" cmd "$R" kill-restore
  [ "$output" = true ]
  # Written missing: no command, the why, even with the old file there.
  bash "$VS" missing cover-test "$SD" "node has no coverage here"
  bash "$VS" index "$SD"
  run bash "$VS" cmd "$R" cover-run
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: node has no coverage here" ]
  run bash "$VS" cmd "$R" lint
  [ "$status" -eq 64 ]
}

@test "cmd's cover-test call runs as trace.sh covers evals it" {
  bash "$VS" new cover-test "$SD"
  awk '/^  verb_not_measured "no body for / { print "  echo \"$V_TEST_FILE|$V_TEST_NAME|$V_OUT\""; next } { print }' "$SD/cover-test" > "$SD/x" && mv "$SD/x" "$SD/cover-test" && chmod +x "$SD/cover-test"
  bash "$VS" manifest cover-test "$SD" status=present
  bash "$VS" index "$SD"
  run_cmd=$(bash "$VS" cmd "$R" cover-run)
  export ROOT=$R TEST_FILE=harness/unit/a-test.js TEST_NAME="adds (two) [x]" OUT=$BATS_TEST_TMPDIR/1.json
  run bash -c 'eval "$1"' covers "$run_cmd"
  [ "$status" -eq 0 ]
  [ "$output" = "harness/unit/a-test.js|adds (two) [x]|$BATS_TEST_TMPDIR/1.json" ]
}
