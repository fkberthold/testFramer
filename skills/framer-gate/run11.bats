#!/usr/bin/env bats
# Run 11's gate stops, and run 10's two, replayed through provenance.py and
# route.sh (testFramer-own.186). tests/run11-gate/r11 and r10 hold each
# bead's test files as merged, the entries they cite, the SUT functions at
# their own line numbers, and the gate logs the run wrote.
#
# Six of run 11's 9 live reads were false. Three layer runners stopped on
# pytest.ini or requirements.txt, files a run script names that hold no
# test. Two of them, and three test beads, stopped as "oracle unclear",
# though each holds values built from its own input to a rule the entry
# states in words. The 3 true stops stay: 2 strict xfails and a second rework.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  P="$BATS_TEST_DIRNAME/provenance.py"
  RT="$BATS_TEST_DIRNAME/route.sh"
  D="$BATS_TEST_TMPDIR"
  S=sut/Whatsapp_Chat_Exporter
}

# A main branch with run $1's SUT pieces, each at the line its file name gives.
repo() {
  F="$(cd "$BATS_TEST_DIRNAME/../../tests/run11-gate/$1" && pwd)"
  L="$F/logs"
  R="$D/root-$1"
  git init -q -b main "$R"
  mkdir -p "$R/$S"
  cp -r "$F/.framer" "$R/.framer"
  python3 - "$F/$S" "$R/$S" <<'PY'
import os, re, sys
src, dst = sys.argv[1:]
files = {}
for name in sorted(os.listdir(src)):
    base, start = re.match(r"(.+)\.([0-9]+)$", name).groups()
    with open(os.path.join(src, name)) as f:
        files.setdefault(base, []).append((int(start), f.read().rstrip("\n").split("\n")))
for base, parts in files.items():
    out = []
    for start, lines in sorted(parts):
        out += [""] * (start - 1 - len(out)) + lines
    with open(os.path.join(dst, base), "w") as f:
        f.write("\n".join(out) + "\n")
PY
  git -C "$R" add sut && git -C "$R" commit -qm base
}

# Put one bead's files on its own branch, as the worker left them.
branch() {
  local id=$1 f
  shift
  git -C "$R" checkout -q -b "bead/$id" main
  for f in "$@"; do
    mkdir -p "$(dirname "$R/$f")"
    cp "$F/$f" "$R/$f"
  done
  git -C "$R" add harness && git -C "$R" commit -qm "$id"
  git -C "$R" checkout -q main
}

# Check the branch, then route it on the run's own brief, bead and kill logs.
replay() {
  local id=$1
  python3 "$P" check --repo "$R" --branch "bead/$id" --framer "$R/.framer" > "$D/$id.tests"
  cat "$D/$id.tests"
  run bash "$RT" --bead "$L/gate-$id.bead" --tests "$D/$id.tests" --brief "$L/gate-$id.brief" \
    --outside "$L/gate-$id.outside" --stakes "$R/.framer/recon/stakes.md" --kill "$L/gate-$id.kill" --dup "$L/gate-$id.dup"
}

@test "run 11: merge-nodelete holds its own fixture to doc-10, and merges on its own" {
  repo r11
  grep -q 'stop: oracle unclear: harness/component/test_merge_nodelete.py:24' "$L/gate-framer-component-merge-nodelete.route"
  branch framer-component-merge-nodelete harness/component/test_merge_nodelete.py
  replay framer-component-merge-nodelete
  grep -q "^backed: harness/component/test_merge_nodelete.py:24 test_merge_keeps_target_message_and_media_and_adds_new: doc-10 states a rule, and the test holds its own input to it (deleted from device, new from device, new.jpg, old.jpg, b'old.jpg')" "$D/framer-component-merge-nodelete.tests"
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
}

@test "run 11: merge-twice holds its own fixture to inv-1, and merges on its own" {
  repo r11
  grep -q 'stop: oracle unclear: harness/component/test_merge_twice.py:16' "$L/gate-framer-component-merge-twice.route"
  branch framer-component-merge-twice harness/component/test_merge_twice.py
  replay framer-component-merge-twice
  grep -q '^backed: harness/component/test_merge_twice.py:16 test_second_merge_of_same_source_leaves_target_unchanged: inv-1 states a rule, and the test holds its own input to it (2)' "$D/framer-component-merge-twice.tests"
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
}

@test "run 11: import-sanitize's expected HTML is its own input with the unsafe parts cut, so doc-9 backs it" {
  repo r11
  grep -q 'stop: oracle unclear: harness/e2e/test_import_sanitize.py:9' "$L/gate-framer-e2e-import-sanitize.route"
  branch framer-e2e-import-sanitize harness/e2e/test_import_sanitize.py
  replay framer-e2e-import-sanitize
  grep -q '^backed: harness/e2e/test_import_sanitize.py:9 test_import_keeps_only_link_and_break: doc-9 states a rule, and the test holds its own input to it' "$D/framer-e2e-import-sanitize.tests"
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
}

@test "run 11: the unit runner's pytest.ini and requirements.txt pass quietly, and doc-4 with its docstring states the property" {
  repo r11
  grep -q 'stop: check-tests skipped: harness/unit/requirements.txt' "$L/gate-framer-cap-unit-runner.route"
  branch framer-cap-unit-runner harness/unit/run harness/unit/pytest.ini harness/unit/requirements.txt harness/unit/test_pattern.py
  replay framer-cap-unit-runner
  [ -z "$(grep '^skip:' "$D/framer-cap-unit-runner.tests")" ]
  grep -q '^backed: harness/unit/test_pattern.py:20 test_plain_number_is_already_bytes: doc-4 and docstring sut/Whatsapp_Chat_Exporter/utility.py:96 state readable_to_bytes(str(n)) == n' "$D/framer-cap-unit-runner.tests"
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
}

@test "run 11: the component runner's pattern test returns its own input, so its docstring backs it" {
  repo r11
  grep -q 'stop: oracle unclear: harness/component/test_pattern.py:9' "$L/gate-framer-cap-component-runner.route"
  branch framer-cap-component-runner harness/component/run harness/component/pytest.ini harness/component/test_pattern.py
  replay framer-cap-component-runner
  [ -z "$(grep '^skip:' "$D/framer-cap-component-runner.tests")" ]
  grep -q '^backed: harness/component/test_pattern.py:9 test_load_chat_data_returns_the_files_json: docstring sut/Whatsapp_Chat_Exporter/utility.py:306 states a rule, and the test holds its own input to it' "$D/framer-cap-component-runner.tests"
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
}

@test "run 11: the e2e runner's pytest.ini passes quietly, and it merges on its own" {
  repo r11
  grep -q 'stop: check-tests skipped: harness/e2e/pytest.ini' "$L/gate-framer-cap-e2e-runner.route"
  branch framer-cap-e2e-runner harness/e2e/run harness/e2e/pytest.ini harness/e2e/test_pattern.py
  replay framer-cap-e2e-runner
  [ -z "$(grep '^skip:' "$D/framer-cap-e2e-runner.tests")" ]
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
}

@test "run 11: the 3 true stops stay, 2 strict xfails and a second rework" {
  repo r11
  local id
  for id in framer-e2e-device-type framer-unit-tz-offset framer-unit-readable-bytes; do
    run bash "$RT" --bead "$L/gate-$id.bead" --tests "$L/gate-$id.tests" --brief "$L/gate-$id.brief" \
      --outside "$L/gate-$id.outside" --stakes "$R/.framer/recon/stakes.md" --kill "$L/gate-$id.kill" \
      --dup "$L/gate-$id.dup" --origin "$L/gate-$id.origin"
    [ "$status" -eq 1 ]
    [ "$output" = "$(cat "$L/gate-$id.route")" ]
  done
}

@test "run 10: component-merge holds its own chats to inv-1, with no unclear line" {
  repo r10
  grep -q 'stop: oracle unclear: harness/component/test_merge_keeps_target.py:23' "$L/gate-framer-component-merge.route"
  branch framer-component-merge harness/component/test_merge_keeps_target.py
  replay framer-component-merge
  [ -z "$(grep '^unclear:' "$D/framer-component-merge.tests")" ]
  grep -q '^backed: harness/component/test_merge_keeps_target.py:23 test_merge_keeps_every_target_message_and_media_file: inv-1 states a rule, and the test holds its own input to it' "$D/framer-component-merge.tests"
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
}

@test "run 10: android-contacts' message check and loaded names are backed, with no unclear line" {
  repo r10
  [ "$(grep -c 'stop: oracle unclear: harness/component/test_android_contacts.py' "$L/gate-framer-component-android-contacts.route")" -eq 2 ]
  branch framer-component-android-contacts harness/component/test_android_contacts.py
  replay framer-component-android-contacts
  [ -z "$(grep '^unclear:' "$D/framer-component-android-contacts.tests")" ]
  grep -q '^backed: harness/component/test_android_contacts.py:18 test_empty_wa_db_warns_enrich_from_vcards: doc-10 names consider using --enrich-from-vcards' "$D/framer-component-android-contacts.tests"
  grep -q '^backed: harness/component/test_android_contacts.py:41 test_filled_wa_db_loads_names: .* holds its own input to it (Alice, bob_wa)' "$D/framer-component-android-contacts.tests"
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
}
