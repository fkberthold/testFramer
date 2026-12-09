#!/usr/bin/env bats
# Run 9's gate stops, replayed through provenance.py and route.sh
# (testFramer-own.163). tests/run9-gate holds the four beads' test files as
# the gate saw them, the entries and picks they cite, the SUT functions at
# their own line numbers, and the route lines run 9 printed. Six stops were
# false and come out backed: a test held to a second oracle that names no
# value, three properties the Claim states, a negated message check, and
# 1MB == 1048576. The true stops stay: the capability, the strict xfail,
# the bytes encoding guess and a characterization test in a risk module.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  P="$BATS_TEST_DIRNAME/provenance.py"
  RT="$BATS_TEST_DIRNAME/route.sh"
  F="$BATS_TEST_DIRNAME/../../tests/run9-gate"
  R="$BATS_TEST_TMPDIR/root"
  D="$BATS_TEST_TMPDIR"
  S=sut/Whatsapp_Chat_Exporter
  git init -q -b main "$R"
  mkdir -p "$R/$S" "$R/harness/unit" "$R/harness/component"
  cp -r "$F/.framer" "$R/.framer"
  # Each SUT piece is named for the line it starts on, so the docstrings the
  # tests cite (utility.py:96 and :854, android_handler.py:23) sit there.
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

# Put one bead's test file on its own branch, as the worker left it.
branch() {
  git -C "$R" checkout -q -b "bead/$1" main
  cp "$F/$2" "$R/$2"
  git -C "$R" add "$2" && git -C "$R" commit -qm "$1"
  git -C "$R" checkout -q main
}

# Check the branch and route it, as the gate's precheck and route steps do.
replay() {
  local id=$1 labels=$2 desc=$3
  shift 3
  python3 "$P" check --repo "$R" --branch "bead/$id" --framer "$R/.framer" > "$D/$id.tests"
  printf 'ok: brief matches the red run, lines: 40, budget 120\n' > "$D/$id.brief"
  : > "$D/$id.outside"
  jq -n --arg l "$labels" --arg d "$desc" \
    '[{id: "x", labels: ($l | split(",")), description: ($d | gsub("\\\\n"; "\n")), notes: ""}]' > "$D/$id.bead"
  run bash "$RT" --bead "$D/$id.bead" --tests "$D/$id.tests" --brief "$D/$id.brief" \
    --outside "$D/$id.outside" --stakes "$R/.framer/recon/stakes.md" "$@"
}

@test "run 9: contacts-warning's 2 false stops are backed by doc-4, and it merges on its own" {
  grep -q 'stop: oracle unclear: harness/component/test_contacts_warning.py:24' "$F/logs/gate-framer-component-contacts-warning.route"
  grep -q 'stop: oracle unclear: harness/component/test_contacts_warning.py:38' "$F/logs/gate-framer-component-contacts-warning.route"
  branch framer-component-contacts-warning harness/component/test_contacts_warning.py
  replay framer-component-contacts-warning test,layer:component \
    'x\n\nOracle: doc-4\nTarget: sut/Whatsapp_Chat_Exporter/android_handler.py:41\nFiles: harness/component/test_contacts_warning.py'
  cat "$D/framer-component-contacts-warning.tests"
  grep -q '^backed: harness/component/test_contacts_warning.py:24 test_empty_contacts_warns_enrich_from_vcards: doc-4 names No contacts profiles found' "$D/framer-component-contacts-warning.tests"
  grep -q '^backed: harness/component/test_contacts_warning.py:38 test_empty_contacts_with_vcards_no_hint: doc-4 names --enrich-from-vcards' "$D/framer-component-contacts-warning.tests"
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
}

@test "run 9: unit-runner's digit property is backed by inv-1, so the capability merges on its own (.170)" {
  grep -q 'stop: oracle unclear: harness/unit/test_pattern.py:22' "$F/logs/gate-framer-cap-unit-runner.route"
  branch framer-cap-unit-runner harness/unit/test_pattern.py
  replay framer-cap-unit-runner capability 'x\n\nFiles: harness/unit/run, harness/unit/test_pattern.py'
  cat "$D/framer-cap-unit-runner.tests"
  grep -q '^backed: harness/unit/test_pattern.py:22 test_readable_to_bytes_plain_digits_property: inv-1 states readable_to_bytes(str(n)) == n' "$D/framer-cap-unit-runner.tests"
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
  replay framer-cap-unit-runner capability 'x\n\nFiles: harness/unit/run, harness/unit/test_pattern.py' --unattended
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
}

@test "run 9: size-parse's 1MB and digit-string tests are backed, so only the strict xfail stops it" {
  grep -q "test_size_parse.py:20 test_readable_to_bytes_one_mb_is_binary_megabyte (asserts 1048576" "$F/logs/gate-framer-unit-size-parse.T36.route"
  grep -q 'stop: oracle unclear: harness/unit/test_size_parse.py:9' "$F/logs/gate-framer-unit-size-parse.T36.route"
  branch framer-unit-size-parse harness/unit/test_size_parse.py
  replay framer-unit-size-parse test,layer:unit 'x\n\nOracle: doc-3, inv-1\nFiles: harness/unit/test_size_parse.py'
  cat "$D/framer-unit-size-parse.tests"
  grep -q '^backed: harness/unit/test_size_parse.py:20 test_readable_to_bytes_one_mb_is_binary_megabyte: inv-1 names 1048576' "$D/framer-unit-size-parse.tests"
  grep -q '^backed: harness/unit/test_size_parse.py:9 test_readable_to_bytes_digit_string_is_int: inv-1 states readable_to_bytes(s) == int(s)' "$D/framer-unit-size-parse.tests"
  [ "$status" -eq 1 ]
  [ "$output" = $'stop: strict expected failure, pins a real bug: harness/unit/test_size_parse.py:44 test_readable_to_bytes_bare_decimal_raises_value_error\nroute: live' ]
}

@test "run 9: safe-name's character property is backed, and the bytes encoding guess still stops" {
  grep -q 'stop: oracle unclear: harness/unit/test_safe_name.py:19' "$F/logs/gate-framer-unit-safe-name.route"
  branch framer-unit-safe-name harness/unit/test_safe_name.py
  replay framer-unit-safe-name test,layer:unit 'x\n\nOracle: doc-2\nFiles: harness/unit/test_safe_name.py'
  cat "$D/framer-unit-safe-name.tests"
  grep -q "^backed: harness/unit/test_safe_name.py:19 test_safe_name_output_chars_property: doc-2 states all(c.isalnum() or c in '-_.' for c in out)" "$D/framer-unit-safe-name.tests"
  grep -q '^unclear: harness/unit/test_safe_name.py:34 test_safe_name_bytes_same_as_str_property: the assertions hold no value to compare with doc-2' "$D/framer-unit-safe-name.tests"
  [ "$status" -eq 1 ]
  [ "${#lines[@]}" -eq 2 ]
  [[ ${lines[0]} == "stop: oracle unclear: harness/unit/test_safe_name.py:34 test_safe_name_bytes_same_as_str_property (the assertions hold no value"* ]]
}

@test "run 9: a characterization test in a risk module still stops" {
  cp "$F/logs/gate-framer-component-surv-utility-safe-name-1.tests" "$D/surv.tests"
  printf 'ok: brief matches the red run\n' > "$D/surv.brief"
  : > "$D/surv.outside"
  jq -n '[{id: "x", labels: ["test", "survivor"], description: "x\n\nOracle: char-22\nFiles: harness/component/test_survivor_utility_safe_name_1.py\nProof: apply mutant x_safe_name__mutmut_1 (sut/Whatsapp_Chat_Exporter/utility.py:869) and watch the new test fail", notes: ""}]' > "$D/surv.bead"
  run bash "$RT" --bead "$D/surv.bead" --tests "$D/surv.tests" --brief "$D/surv.brief" --outside "$D/surv.outside" --stakes "$R/.framer/recon/stakes.md"
  [ "$status" -eq 1 ]
  [ "$output" = "$(cat "$F/logs/gate-framer-component-surv-utility-safe-name-1.route")" ]
}

@test "run 9: the stakes lane's line tags a stake [frank] that Frank never typed" {
  run python3 "$P" stakes --framer "$R/.framer" "$R/.framer/recon/stakes.md"
  [ "$status" -eq 1 ]
  [[ $output == *"recon/stakes.md:3: tags a stake [frank], and stakes.md holds no line Frank typed"* ]]
}
