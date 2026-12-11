#!/usr/bin/env bats
# survivors.py's selection and the wrap's value audit (testFramer-own.139).
# Tests are documentation, so a survivor bead must assert something a user
# or caller would notice. tests/run8 holds run 8's survivor rows, source,
# stakes and five harness tests, with names changed. Run 8 made 12 survivor
# beads, all from the argparse block at the top of its top hotspot.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  SP="$BATS_TEST_DIRNAME/survivors.py"
  R8="$BATS_TEST_DIRNAME/../../tests/run8"
  T="$BATS_TEST_TMPDIR"
  echo '[]' > "$T/beads.json"
  PICKS=$'setup_argument_parser__mutmut_(9|12|15|18|38|44|68|92|109|115|133|151)\t'
}

@test "next: run 8's top 5 are validation and merge code, with no argparse setup line" {
  run python3 "$SP" next "$R8" "$T/beads.json" 5
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 5 ]
  [[ $output != *setup_argument_parser* ]]
  [[ $output != *setup_logging* ]]
  [ "$(cut -f1 <<< "$output" | sed 's/.*\.//')" = "$(printf '%s\n' \
    x_validate_args__mutmut_1 \
    'xǁIncrementalMergerǁ_get_json_files__mutmut_12' \
    'xǁIncrementalMergerǁ_has_changes__mutmut_5' \
    'xǁIncrementalMergerǁ_save_merged_data__mutmut_15' \
    'xǁIncrementalMergerǁ_should_copy_media_file__mutmut_2')" ]
}

@test "next: none of run 8's 12 picks is a candidate, and report accepts each with its reason" {
  run python3 "$SP" next "$R8" "$T/beads.json" 2000
  [ "$status" -eq 0 ]
  ! grep -qE "$PICKS" <<< "$output"
  cp -r "$R8" "$T/r8"
  run python3 "$SP" report "$T/r8" "$T/beads.json"
  [ "$status" -eq 0 ]
  grep -E "$PICKS" <<< "$output" > "$T/picks.tsv"
  [ "$(grep -c . "$T/picks.tsv")" -eq 12 ]
  [ "$(cut -f6 "$T/picks.tsv" | sort -u)" = accepted ]
  [ "$(grep -c 'likely equivalent: argparse derives dest' "$T/picks.tsv")" -eq 7 ]
  [ "$(grep -c 'wording-only: changes the .* text of .*, which only --help shows' "$T/picks.tsv")" -eq 5 ]
}

@test "next: setup code at the top of a file loses to a validation function below it" {
  R="$T/root"
  mkdir -p "$R/.framer/gain" "$R/.framer/recon" "$R/sut/app"
  printf 'STATUS: done\nRISK: sut/app/cli.py\n---\nThe export loses messages.\n' > "$R/.framer/recon/stakes.md"
  printf '# rank\tpath\n1\tsut/app/cli.py\n2\tsut/app/util.py\n' > "$R/.framer/recon/hotspots.tsv"
  cat > "$R/.framer/gain/survivors-before.tsv" <<'TSV'
# id	file	line	change	class	equivalent	why
app.cli.x_build_parser__mutmut_1	sut/app/cli.py	3	"--out" -> "--OUT"	behavior	no	w
app.cli.x_setup_logging__mutmut_1	sut/app/cli.py	9	10 -> 11	behavior	no	w
app.cli.x_banner__mutmut_1	sut/app/cli.py	12	1 -> 2	behavior	no	w
app.cli.x_validate_args__mutmut_1	sut/app/cli.py	40	< -> <=	behavior	no	w
app.cli.x_validate_args__mutmut_2	sut/app/cli.py	41	and -> or	behavior	no	w
app.cli.x_main__mutmut_1	sut/app/cli.py	60	not -> ''	behavior	no	w
app.util.x_export__mutmut_1	sut/app/util.py	5	+ -> -	behavior	no	w
TSV
  run python3 "$SP" next "$R" "$T/beads.json" 7
  [ "$status" -eq 0 ]
  # validate first, then main in the same risk file, then export outside
  # RISK, and setup code last, whatever its line.
  [ "$(cut -f1 <<< "$output" | sed 's/^app\.//' | paste -sd' ')" = \
    "cli.x_validate_args__mutmut_1 cli.x_validate_args__mutmut_2 cli.x_main__mutmut_1 util.x_export__mutmut_1 cli.x_build_parser__mutmut_1 cli.x_setup_logging__mutmut_1 cli.x_banner__mutmut_1" ]
}

@test "next: a function stakes.md names counts as one with stakes" {
  R="$T/root"
  mkdir -p "$R/.framer/gain" "$R/.framer/recon" "$R/sut/app"
  printf 'STATUS: done\nRISK: sut/app/a.py\n---\nA wrong tally_votes result picks the wrong winner.\n' > "$R/.framer/recon/stakes.md"
  printf '# id\tfile\tline\tchange\tclass\tequivalent\twhy\na.x_tidy__mutmut_1\tsut/app/a.py\t2\t1 -> 2\tbehavior\tno\tw\na.x_tally_votes__mutmut_1\tsut/app/a.py\t9\t1 -> 2\tbehavior\tno\tw\n' > "$R/.framer/gain/survivors-before.tsv"
  run python3 "$SP" next "$R" "$T/beads.json" 1
  [ "$output" = $'a.x_tally_votes__mutmut_1\tsut/app/a.py' ]
}

@test "audit: run 8's --help tests pin wording, and its doc and pick tests meet the bar" {
  W="$T/w"
  cp -r "$R8" "$W"
  git -C "$W" init -q -b main
  git -C "$W" add -A
  git -C "$W" commit -qm fixture
  run python3 "$SP" audit "$W"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "# 7 tests: 2 pin wording, 5 meet the value bar" ]
  grep -P '\tpins-wording\t' <<< "$output" | cut -f3 | sort > "$T/flagged"
  [ "$(cat "$T/flagged")" = $'test_help_description_names_html_history\ntest_help_lists_device_type_group' ]
  grep -qP 'test_headline_without_placeholder_is_refused\tok\t' <<< "$output"
  grep -qP 'test_safe_name_keeps_dots_joins_words_with_hyphen\tok\t' <<< "$output"
  [ "$(tail -n +2 "$W/.framer/value-audit.tsv")" = "$(tail -n +2 <<< "$output")" ]
}

@test "resolve: a mutant id stays, a file:line or range gives the survivors on it, and nothing else gives none" {
  mkdir -p "$T/r/.framer/gain"
  printf '# id\tfile\tline\tchange\tclass\tequivalent\twhy\na.m_1\tsut/app/x.py\t4\tc\tbehavior\tno\tw\na.m_2\tsut/app/x.py\t4\tc\tbehavior\tno\tw\na.m_3\tsut/app/x.py\t9\tc\tbehavior\tno\tw\n' > "$T/r/.framer/gain/survivors-before.tsv"
  run python3 "$SP" resolve "$T/r" a.m_3
  [ "$status" -eq 0 ]
  [ "$output" = a.m_3 ]
  run python3 "$SP" resolve "$T/r" sut/app/x.py:4
  [ "$output" = "$(printf 'a.m_1\na.m_2')" ]
  run python3 "$SP" resolve "$T/r" app/x.py:4-9
  [ "$output" = "$(printf 'a.m_1\na.m_2\na.m_3')" ]
  run python3 "$SP" resolve "$T/r" sut/app/x.py:5
  [ "$status" -eq 1 ]
  [ -z "$output" ]
  run python3 "$SP" resolve "$T/r" a.m_9
  [ "$status" -eq 1 ]
}

# testFramer-own.162 and .169: run 9 made 22 survivor beads, one a mutant,
# 14 of them in IncrementalMerger. tests/run9 holds that run's survivor rows
# for utility.py and data_model.py, as run 9's triage wrote them, with the
# source and names changed.
R9_DIR="$BATS_TEST_DIRNAME/../../tests/run9"

@test "pick: run 9's survivors make at most one bead a function, grouped, with no log-only or killed mutant" {
  cp -r "$R9_DIR" "$T/r9"
  run python3 "$SP" pick "$T/r9" "$T/beads.json" 60 10 27 "$T/out"
  [ "$status" -eq 0 ]
  n=$output
  [ "$n" -gt 5 ]
  jq -r '.nodes[].description' "$T/out/graph.json" | sed -n 's/^Driver: //p' > "$T/drivers"
  [ "$(grep -c . "$T/drivers")" -eq "$n" ]
  # One bead a function: the function part of each Driver's first mutant.
  sed -E 's/^survivor [^ ,]*\.(x_|xǁ)([^ ,]*)__mutmut_[0-9]+.*/\2/' "$T/drivers" | sort > "$T/fns"
  [ "$(sort -u "$T/fns" | grep -c .)" -eq "$n" ]
  # Several mutants share a bead, and none holds more than SURVIVOR_GROUP (4).
  awk -F', ' 'NF > 1' "$T/drivers" | grep -q .
  ! awk -F', ' 'NF > 4' "$T/drivers" | grep -q .
  # merge__mutmut_22 and _29 only change a name the callee logs.
  ! grep -qE 'merge__mutmut_(22|29)\b' "$T/drivers"
  grep -qP 'merge__mutmut_22\t.*\twording-only: the argument reaches only log text in _copy_new_file' "$T/r9/.framer/gain/survivors-accepted.tsv"
  # mutmut_11's exit code change is behavior again, though the old file hid it.
  python3 "$SP" next "$T/r9" "$T/beads.json" 500 | grep -q '_get_json_files__mutmut_11'
  ! grep -q '_get_json_files__mutmut_11' "$T/r9/.framer/gain/survivors-accepted.tsv"
  # Each bead's brief keeps log text out of its asserts.
  [ "$(jq '[.nodes[] | select(.description | test("Don.t assert log or message text"))] | length' "$T/out/graph.json")" -eq "$n" ]
}

@test "pick: a survivor a merged test already killed makes no bead, and a function with an open bead waits" {
  cp -r "$R9_DIR" "$T/r9"
  printf '# mutant\tfile\tbead\ttest\tminute\tresult\n' > "$T/r9/.framer/gain/survivor-kills.tsv"
  grep -P '^chat_exporter\.utility\.x_safe_name__mutmut_\d+\t.*\tbehavior\t' "$T/r9/.framer/gain/survivors-before.tsv" | cut -f1,2 |
    awk -F'\t' -v OFS='\t' '{ print $1, $2, "framer-unit-safe-name", "t::t", 14, "killed" }' >> "$T/r9/.framer/gain/survivor-kills.tsv"
  printf '[{"id": "framer-unit-safe-name", "status": "closed", "description": ""}, {"id": "framer-component-surv-x", "status": "in_progress", "labels": ["survivor"], "description": "Driver: survivor chat_exporter.utility.x_bytes_to_readable__mutmut_1"}]' > "$T/b.json"
  python3 "$SP" pick "$T/r9" "$T/b.json" 60 10 27 "$T/out" >/dev/null
  run jq -r '.nodes[].description' "$T/out/graph.json"
  [[ $output != *x_safe_name__mutmut_* ]]
  [[ $output != *x_bytes_to_readable__mutmut_* ]]
}

# --- Steering to uncovered code (testFramer-own.174) ---
# Run 9's survivor beads killed few mutants each, while all 1094 mutants in
# ios_handler.py sat in code no harness test ran.

steer_root() {
  R="$T/root"
  mkdir -p "$R/.framer/gain" "$R/.framer/recon" "$R/.framer/logs/mutation/inc/covers/b1" "$R/sut/app"
  printf 'STATUS: done\nRISK: sut/app/merge.py, sut/app/ios.py\n---\nThe export loses messages.\n' > "$R/.framer/recon/stakes.md"
  cat > "$R/.framer/gain/survivors-before.tsv" <<'TSV'
# id	file	line	change	class	equivalent	why
app.merge.x_merge_chats__mutmut_1	sut/app/merge.py	4	< -> <=	behavior	no	w [claude]
app.merge.x_merge_chats__mutmut_2	sut/app/merge.py	5	and -> or	behavior	no	w [claude]
app.ios.x_read_messages__mutmut_1	sut/app/ios.py	7	+ -> -	behavior	no	w [claude]
app.util.x_pad__mutmut_1	sut/app/util.py	3	1 -> 2	behavior	no	w [claude]
TSV
  printf '# rank\tpath\n1\tsut/app/merge.py\n' > "$R/.framer/recon/hotspots.tsv"
  # Harness tests reach merge.py and util.py, never ios.py.
  printf 'test\tfile\tlines\tbranches\tonly\tonly_branches\tnote\nharness/unit/test_m.py::test_a\tsut/app/merge.py\t9\t1\t2\t1\t\nharness/unit/test_m.py::test_b\tsut/app/util.py\t3\t0\t1\t0\t\n' > "$R/.framer/logs/mutation/inc/covers/b1/covers.tsv"
  # Three merged survivor beads, one kill between them.
  printf '# mutant\tfile\tbead\ttest\tminute\tresult\napp.merge.x_old__mutmut_1\tsut/app/merge.py\tframer-unit-surv-merge-1\tt\t20\tkilled\n' > "$R/.framer/gain/survivor-kills.tsv"
  cat > "$T/beads.json" <<'JSON'
[{"id": "framer-unit-surv-merge-1", "status": "closed", "labels": ["survivor", "test"], "closed_at": "2026-12-05T01:00:00Z", "description": "Driver: survivor app.merge.x_old__mutmut_1"},
 {"id": "framer-unit-surv-merge-2", "status": "closed", "labels": ["survivor", "test"], "closed_at": "2026-12-05T01:10:00Z", "description": "Driver: survivor app.merge.x_old__mutmut_2"},
 {"id": "framer-unit-surv-merge-3", "status": "closed", "labels": ["survivor", "test"], "closed_at": "2026-12-05T01:20:00Z", "description": "Driver: survivor app.merge.x_old__mutmut_3"}]
JSON
}

@test "next: when survivor beads yield few kills each, uncovered high-risk code comes first" {
  steer_root
  run python3 "$SP" next "$R" "$T/beads.json" 4
  [ "$status" -eq 0 ]
  [ "$(head -1 <<<"$output" | cut -f1)" = app.ios.x_read_messages__mutmut_1 ]
  # Without the low yield, the merge function keeps its place.
  printf 'app.merge.x_old__mutmut_2\tsut/app/merge.py\tframer-unit-surv-merge-2\tt\t30\tkilled\napp.merge.x_old__mutmut_4\tsut/app/merge.py\tframer-unit-surv-merge-2\tt\t30\tkilled\napp.merge.x_old__mutmut_3\tsut/app/merge.py\tframer-unit-surv-merge-3\tt\t40\tkilled\napp.merge.x_old__mutmut_5\tsut/app/merge.py\tframer-unit-surv-merge-3\tt\t40\tkilled\napp.merge.x_old__mutmut_6\tsut/app/merge.py\tframer-unit-surv-merge-1\tt\t40\tkilled\n' >> "$R/.framer/gain/survivor-kills.tsv"
  run python3 "$SP" next "$R" "$T/beads.json" 4
  [ "$(head -1 <<<"$output" | cut -f1)" = app.merge.x_merge_chats__mutmut_1 ]
}

@test "pick: a steered refill says why in its log line" {
  steer_root
  mkdir -p "$T/out"
  run python3 "$SP" pick "$R" "$T/beads.json" 1 10 40 "$T/out"
  [ "$status" -eq 0 ]
  grep -q "steered to code no harness test runs: the last 3 survivor beads killed 1 mutant, 0.3 each" "$T/out/log.txt"
  grep -q 'from survivor app.ios.x_read_messages__mutmut_1' "$T/out/log.txt"
}

# --- Fresh kills and untested risk code (testFramer-own.185) ---
# Run 10's refills named validate_args mutants main already killed, twice,
# and never reached android_handler (2134 mutants, no test before) or
# ios_handler, since a no-tests mutant was never a candidate. Workers sat
# idle from T+29 while that code waited.

# uncov_root: steer_root plus no-tests mutants. read_calls and read_media in
# risk file ios.py have no test. setup_logging is setup code, pad_more isn't
# in a risk file, read_old the harness killed and read_db it reached.
uncov_root() {
  steer_root
  cat > "$R/.framer/gain/mutants-before.tsv" <<'TSV'
app.merge.x_merge_chats__mutmut_1	sut/app/merge.py	4	survived	< -> <=	boundary
app.merge.x_merge_chats__mutmut_2	sut/app/merge.py	5	survived	and -> or	logic
app.ios.x_read_messages__mutmut_1	sut/app/ios.py	7	survived	+ -> -	arith
app.util.x_pad__mutmut_1	sut/app/util.py	3	survived	1 -> 2	number
app.ios.x_read_calls__mutmut_1	sut/app/ios.py	10	no-tests	< -> <=	boundary
app.ios.x_read_calls__mutmut_2	sut/app/ios.py	11	no-tests	== -> !=	boundary
app.ios.x_read_media__mutmut_1	sut/app/ios.py	20	no-tests	and -> or	logic
app.ios.x_setup_logging__mutmut_1	sut/app/ios.py	30	no-tests	10 -> 11	number
app.util.x_pad_more__mutmut_1	sut/app/util.py	9	no-tests	1 -> 2	number
app.ios.x_read_old__mutmut_1	sut/app/ios.py	40	no-tests	1 -> 2	number
app.ios.x_read_db__mutmut_1	sut/app/ios.py	50	no-tests	1 -> 2	number
TSV
  cat > "$R/.framer/gain/mutants-harness.tsv" <<'TSV'
app.ios.x_read_calls__mutmut_1	sut/app/ios.py	10	not-reached	< -> <=	boundary
app.ios.x_read_calls__mutmut_2	sut/app/ios.py	11	not-reached	== -> !=	boundary
app.ios.x_read_media__mutmut_1	sut/app/ios.py	20	not-reached	and -> or	logic
app.ios.x_setup_logging__mutmut_1	sut/app/ios.py	30	not-reached	10 -> 11	number
app.util.x_pad_more__mutmut_1	sut/app/util.py	9	not-reached	1 -> 2	number
app.ios.x_read_old__mutmut_1	sut/app/ios.py	40	killed	1 -> 2	number
app.ios.x_read_db__mutmut_1	sut/app/ios.py	50	survived	1 -> 2	number
TSV
}

@test "next: a survivor main already kills is no candidate, from the per-merge run, a kill check or a kill trace" {
  uncov_root
  echo '[]' > "$T/beads.json"
  printf 'app.merge.x_merge_chats__mutmut_1\tsut/app/merge.py\t4\tkilled\t< -> <=\tboundary\n' >> "$R/.framer/gain/mutants-harness.tsv"
  mkdir -p "$R/.framer/logs/kill" "$R/.framer/logs/mutation/inc/kills"
  # The gate's kill check found only a test already on main kills it.
  echo 'old app.merge.x_merge_chats__mutmut_2 sut/app/merge.py harness.e2e::test_x' > "$R/.framer/logs/kill/framer-e2e-surv-x.kills"
  printf 'mutant\tfile\tclassname\tname\napp.util.x_pad__mutmut_1\tsut/app/util.py\tharness.unit\ttest_p\n' > "$R/.framer/logs/mutation/inc/kills/kills.tsv"
  run python3 "$SP" next "$R" "$T/beads.json" 20
  [ "$status" -eq 0 ]
  [ "$(cut -f1 <<<"$output" | grep -c -e merge_chats -e x_pad__)" -eq 0 ]
  grep -q x_read_messages__mutmut_1 <<<"$output"
}

@test "next: untested functions in risk modules join the refill, one after each survivor function, and lead when the yield is low" {
  uncov_root
  echo '[]' > "$T/beads.json"
  run python3 "$SP" next "$R" "$T/beads.json" 20
  [ "$status" -eq 0 ]
  [ "$(cut -f1 <<<"$output" | sed 's/^app\.//; s/__mutmut_/_/' | paste -sd' ')" = \
    "merge.x_merge_chats_1 ios.x_read_calls_1 ios.x_read_calls_2 ios.x_read_messages_1 merge.x_merge_chats_2 ios.x_read_media_1 util.x_pad_1" ]
  # The low yield from steer_root's beads puts untested code first.
  uncov_root
  run python3 "$SP" next "$R" "$T/beads.json" 1
  [ "$(cut -f1 <<<"$output")" = app.ios.x_read_calls__mutmut_1 ]
}

@test "pick: an untested function makes one characterization bead that names its mutants and says no test runs it" {
  uncov_root
  mkdir -p "$T/out"
  run python3 "$SP" pick "$R" "$T/beads.json" 1 10 40 "$T/out"
  [ "$status" -eq 0 ]
  [ "$output" = 1 ]
  [ "$(jq -r '.nodes[0].title' "$T/out/graph.json")" = "Untested (characterization): ios.py read_calls, 2 mutants" ]
  jq -r '.nodes[0].description' "$T/out/graph.json" > "$T/desc"
  grep -qx 'Driver: survivor app.ios.x_read_calls__mutmut_1, survivor app.ios.x_read_calls__mutmut_2' "$T/desc"
  grep -qx 'Kind: characterization' "$T/desc"
  grep -q 'No harness test runs `read_calls`' "$T/desc"
  [ "$(jq -r '.nodes[0].labels | index("uncovered") != null' "$T/out/graph.json")" = true ]
  grep -q 'No test runs it' "$T/out/entries.md"
  grep -q '^from untested app.ios.x_read_calls__mutmut_1: ' "$T/out/log.txt"
}

@test "pick: a proposal on a no-tests mutant outside the risk files still drafts a test bead" {
  uncov_root
  echo '[]' > "$T/beads.json"
  mkdir -p "$T/out"
  run python3 "$SP" pick "$R" "$T/beads.json" 1 10 40 "$T/out" app.util.x_pad_more__mutmut_1
  [ "$status" -eq 0 ]
  [ "$output" = 1 ]
  jq -r '.nodes[0].description' "$T/out/graph.json" | grep -qx 'Driver: survivor app.util.x_pad_more__mutmut_1'
}

@test "next: an untested risk file the harness never reaches comes before one it partly reaches" {
  uncov_root
  echo '[]' > "$T/beads.json"
  printf 'STATUS: done\nRISK: sut/app/merge.py, sut/app/ios.py, sut/app/store.py\n---\nThe export loses messages.\n' > "$R/.framer/recon/stakes.md"
  printf 'app.store.x_rows__mutmut_1\tsut/app/store.py\t3\tno-tests\t1 -> 2\tnumber\n' >> "$R/.framer/gain/mutants-before.tsv"
  printf 'app.store.x_rows__mutmut_1\tsut/app/store.py\t3\tnot-reached\t1 -> 2\tnumber\n' >> "$R/.framer/gain/mutants-harness.tsv"
  run python3 "$SP" next "$R" "$T/beads.json" 20
  [ "$status" -eq 0 ]
  # store.py: 1 of 1 untested. ios.py: 4 of 8, so its functions wait.
  ids=$(cut -f1 <<<"$output" | sed 's/^app\.//; s/__mutmut_/_/' | paste -sd' ')
  [[ $ids == "merge.x_merge_chats_1 store.x_rows_1 ios.x_read_messages_1 "* ]]
}

# --- Untested code from coverage (testFramer-own.194) ---
# Run 10's mutation sample held no ios_handler mutant, since ios_handler
# wasn't on the RISK line, so steering from mutants never reached iOS,
# though no test ran a line of it. stakes.md ranked iOS parsing 4th.

cov_root() {
  R="$T/root"
  mkdir -p "$R/.framer/gain" "$R/.framer/recon" "$R/.framer/logs/coverage" "$R/.framer/logs/mutation/inc/covers/b1/covers" "$R/sut/app"
  printf 'STATUS: done\nRISK: sut/app/merge.py\n---\nRanked areas\n4. iOS parsing: sut/app/ios_handler.py, same blast for iOS users.\n' > "$R/.framer/recon/stakes.md"
  printf 'def merge_chats(a, b):\n    if len(a) < len(b):\n        a, b = b, a\n    return a + b\n' > "$R/sut/app/merge.py"
  cat > "$R/sut/app/ios_handler.py" <<'PY'
import logging


class IOS:
    def read_messages(self, rows):
        out = []
        for r in rows:
            out.append(r)
        return out

    def read_contacts(self, db):
        names = db.names()
        return sorted(names)

    def tiny(self):
        return 1


def setup_logging(level):
    logging.basicConfig(level=level)
    return level
PY
  git init -q "$R" && git -C "$R" add sut
  printf '# id\tfile\tline\tchange\tclass\tequivalent\twhy\napp.merge.x_merge_chats__mutmut_1\tsut/app/merge.py\t2\t< -> <=\tbehavior\tno\tw [claude]\n' > "$R/.framer/gain/survivors-before.tsv"
  printf 'app.merge.x_merge_chats__mutmut_1\tsut/app/merge.py\t2\tsurvived\t< -> <=\tboundary\n' > "$R/.framer/gain/mutants-before.tsv"
  # The SUT suite at recon ran merge.py and only ios_handler's class and def lines.
  printf '{"files": {"app/merge.py": {"executed_lines": [1, 2, 3, 4], "missing_lines": []}, "app/ios_handler.py": {"executed_lines": [1, 4, 5, 11, 15, 19], "missing_lines": [6, 7, 8, 9, 12, 13, 16, 20, 21]}}}\n' > "$R/.framer/logs/coverage/coverage.json"
  # A merged harness test runs read_contacts.
  printf '{"files": {"%s/sut/app/ios_handler.py": {"executed_lines": [12, 13]}}}\n' "$R" > "$R/.framer/logs/mutation/inc/covers/b1/covers/1.json"
  echo '[]' > "$T/beads.json"
}

@test "next: an untested function in a module stakes.md names is a candidate with no mutant, from coverage" {
  cov_root
  run python3 "$SP" next "$R" "$T/beads.json" 10
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$(cut -f1 <<<"$output" | paste -sd' ')" = "app.merge.x_merge_chats__mutmut_1 hole:sut/app/ios_handler.py:5-9" ]
  # Without the recon report there's no evidence that nothing runs it.
  rm "$R/.framer/logs/coverage/coverage.json"
  run python3 "$SP" next "$R" "$T/beads.json" 10
  [ "$output" = $'app.merge.x_merge_chats__mutmut_1\tsut/app/merge.py' ]
}

@test "pick: an untested function with no mutant makes a characterization bead on a hole, and asks Frank with a level" {
  cov_root
  mkdir -p "$T/out"
  run python3 "$SP" pick "$R" "$T/beads.json" 2 10 29 "$T/out"
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$output" = 2 ]
  [ "$(jq -r '.nodes[1].title' "$T/out/graph.json")" = "Untested (characterization): ios_handler.py read_messages, lines 5-9" ]
  jq -r '.nodes[1].description' "$T/out/graph.json" > "$T/desc"
  grep -qx 'Driver: hole sut/app/ios_handler.py:5-9' "$T/desc"
  grep -qx 'Kind: characterization' "$T/desc"
  grep -q 'not the SUT.s suite and not the harness' "$T/desc"
  [ "$(jq -r '.nodes[1].labels | index("uncovered") != null' "$T/out/graph.json")" = true ]
  grep -q '^Claim: `read_messages` at sut/app/ios_handler.py:5-9 keeps its current outcomes' "$T/out/entries.md"
  num=$(sed -n 's/^### char-\([0-9]*\) .*/\1/p' "$T/out/entries.md" | tail -1)
  grep -qx "## intent-char-$num" "$T/out/picks.md"
  grep -qx "Level: unit with a characterization oracle now (char-$num), spec once you answer" "$T/out/picks.md"
  grep -qx 'Pick: char \[default\]' "$T/out/picks.md"
  grep -q '^from untested hole:sut/app/ios_handler.py:5-9: ' "$T/out/log.txt"
  # Once a bead names the hole, it's no candidate again.
  jq '[.nodes[1] + {status: "open"}]' "$T/out/graph.json" > "$T/beads.json"
  run python3 "$SP" next "$R" "$T/beads.json" 10
  [[ $output != *hole:* ]]
}

# A repo where android-style data loops starve: the e2e test's fixture
# writes no media, call or system rows (testFramer-28x). starved.bats
# documents the blocks themselves.
starved_root() {
  R="$T/sroot"
  mkdir -p "$R/.framer/gain" "$R/.framer/recon" "$R/.framer/logs/trace/covers" "$R/sut/app" "$R/harness/e2e" "$R/harness/support/fakedb"
  sed -n '/^  cat > "\$R\/sut\/app\/store.py" <<.EOF.$/,/^EOF$/p' "$BATS_TEST_DIRNAME/starved.bats" | sed '1d;$d' > "$R/sut/app/store.py"
  printf 'from fakedb import build\n\ndef test_export():\n    pass\n' > "$R/harness/e2e/test_export.py"
  : > "$R/harness/support/fakedb/__init__.py"
  printf 'STATUS: done\nRISK: sut/app/store.py\n---\n' > "$R/.framer/recon/stakes.md"
  : > "$R/.framer/expectations.md"
  printf '# id\tfile\tline\tchange\tclass\tequivalent\twhy\napp.store.x_filtered__mutmut_1\tsut/app/store.py\t35\tin -> not in\tbehavior\tno\tw\n' > "$R/.framer/gain/survivors-before.tsv"
  printf '{"files": {"app/store.py": {"executed_lines": [1, 2, 3, 6, 9, 15, 16, 17, 18, 24, 25, 29, 32, 33, 34, 35, 36, 37, 38, 41, 42, 43, 44, 47], "missing_lines": [4, 5, 10, 11, 12, 19, 20, 21, 26, 27, 28, 48, 49, 50]}}}\n' \
    > "$R/.framer/logs/trace/covers/1.json"
  echo 'harness/e2e/test_export.py::test_export' > "$R/.framer/logs/trace/covers/1.id"
  git -C "$R" init -q -b main && git -C "$R" add harness && git -C "$R" commit -qm h
  echo '[]' > "$T/beads.json"
  export STARVED_REFILL_MIN=3
}

@test "next: a fixture gap comes before survivors" {
  starved_root
  run python3 "$SP" next "$R" "$T/beads.json" 2
  [ "$status" -eq 0 ]
  [ "$(cut -f1 <<<"$output" | paste -sd' ')" = "hole:sut/app/store.py:4-5 app.store.x_filtered__mutmut_1" ]
  # Blocks under STARVED_REFILL_MIN (10 by default) stay out.
  STARVED_REFILL_MIN=10 run python3 "$SP" next "$R" "$T/beads.json" 2
  [ "$output" = $'app.store.x_filtered__mutmut_1\tsut/app/store.py' ]
}

@test "pick: blocks behind one fixture make one bead that extends it, ahead of the survivor" {
  starved_root
  mkdir -p "$T/out"
  run python3 "$SP" pick "$R" "$T/beads.json" 2 10 30 "$T/out"
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$output" = 2 ]
  [ "$(jq -r '.nodes[0].id' "$T/out/graph.json")" = framer-e2e-fixture-fakedb-read-media ]
  [ "$(jq -r '.nodes[0].title' "$T/out/graph.json")" = "Fixture gap (characterization): fakedb rows for read_media, read_calls, handle" ]
  [ "$(jq -r '.nodes[0].labels | join(" ")' "$T/out/graph.json")" = "reserve survivor starved layer:e2e" ]
  jq -r '.nodes[0].description' "$T/out/graph.json" > "$T/desc"
  grep -qx 'Driver: hole sut/app/store.py:4-5, hole sut/app/store.py:19-21, hole sut/app/store.py:26-28' "$T/desc"
  grep -qx 'Files: harness/e2e/test_fixture_fakedb_read_media.py, harness/support/fakedb/' "$T/desc"
  grep -qx 'Kind: characterization' "$T/desc"
  grep -q '`read_media` at sut/app/store.py:4-5 loops over rows of media, chat (5 statements)' "$T/desc"
  grep -q '`read_calls` at sut/app/store.py:19-21 returns early with no calls (3 statements)' "$T/desc"
  grep -q "\`handle\` at sut/app/store.py:26-28 never sees a row where msg\['status'\] == 6 (3 statements)" "$T/desc"
  grep -q 'keeping its defaults so no test on main changes' "$T/desc"
  grep -q '^Claim: `read_media` at sut/app/store.py:4-5, `read_calls` at sut/app/store.py:19-21, `handle` at sut/app/store.py:26-28 keep their current outcomes' "$T/out/entries.md"
  grep -q '^from fixture gap sut/app/store.py:4-5, sut/app/store.py:19-21, sut/app/store.py:26-28: .* 11 statements behind harness/support/fakedb$' "$T/out/log.txt"
  [ "$(jq -r '.nodes[1].id' "$T/out/graph.json")" = framer-unit-surv-store-filtered-1 ]
  # Once a bead names the blocks, they're no candidate again.
  jq '[.nodes[0] + {status: "closed"}]' "$T/out/graph.json" > "$T/beads.json"
  run python3 "$SP" next "$R" "$T/beads.json" 5
  [[ $output != *hole:* ]]
}

@test "pick: a fixture an open bead owns makes no fixture bead until that bead closes" {
  starved_root
  printf '[{"id": "framer-cap-fakedb", "status": "open", "labels": [], "description": "Files: harness/support/fakedb/"}]\n' > "$T/beads.json"
  mkdir -p "$T/out"
  run python3 "$SP" pick "$R" "$T/beads.json" 2 10 30 "$T/out"
  [ "$status" -eq 0 ]
  [ "$(jq -r '[.nodes[].labels | index("starved")] | map(select(. != null)) | length' "$T/out/graph.json")" -eq 0 ]
  jq '.[0].status = "closed"' "$T/beads.json" > "$T/b2" && mv "$T/b2" "$T/beads.json"
  run python3 "$SP" pick "$R" "$T/beads.json" 1 10 30 "$T/out"
  [ "$(jq -r '.nodes[0].labels | index("starved") != null' "$T/out/graph.json")" = true ]
}

# Smoke run cc-smoke-3 (2026-12-11): a StrykerJS stable id gave the slug
# "shared-389-Literal1", so the bead id held a capital and check-plan
# refused every survivor bead from it.
@test "slug: a StrykerJS stable id gives a lowercase slug a bead id takes" {
  run python3 -c "
import importlib.util
spec = importlib.util.spec_from_file_location('s', '$SP'); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
print(m.slug('lib/shared.js#389:12:StringLiteral:1', 'sut/lib/shared.js', 389))"
  [ "$status" -eq 0 ]
  [[ $output =~ ^[a-z0-9-]+$ ]]
  [[ $output == shared-389-* ]]
}

# testFramer-6w8.30: smoke run cc-smoke-3's survivor beads each owned a
# folder named by a rig slug, and `framer pr --dry-run` listed
# test/survivor-pocompiler-195-rator159/po-compiler-survivor-test.js for a
# stranger's repo. A JS layer's new file takes the module's name and the
# layer's own suffix.
@test "a JS survivor test is named for its module in the layer's style, never a rig slug" {
  run python3 -c '
import sys; sys.path.insert(0, sys.argv[1])
import survivors as s
files = ["harness/unit/po-parser-test.js", "harness/unit/shared-test.js"]
print(s.test_path("/r", "unit", "pocompiler-195-rator159", files, "pocompiler"))
print(s.test_path("/r", "unit", "pocompiler-195-rator159-2", files, "pocompiler", 2))
print(s.test_path("/r", "unit", "x-1-y", ["harness/unit/a.spec.ts"], "poCompiler"))
print(s.test_path("/r", "unit", "x-1-y", ["harness/unit/a.test.mjs"], "po_compiler"))
# Python keeps its names, module and function from the slug.
print(s.test_path("/r", "unit", "contacts-enrich-10", ["harness/unit/test_a.py"], "contacts"))
# No file to copy a style from: the old folder.
print(s.test_path("/r", "unit", "x-1-y", [], "pocompiler"))
' "$BATS_TEST_DIRNAME"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = harness/unit/pocompiler-survivor-test.js ]
  [ "${lines[1]}" = harness/unit/pocompiler-survivor-2-test.js ]
  [ "${lines[2]}" = harness/unit/po-compiler-survivor.spec.ts ]
  [ "${lines[3]}" = harness/unit/po-compiler-survivor.test.mjs ]
  [ "${lines[4]}" = harness/unit/test_survivor_contacts_enrich_10.py ]
  [ "${lines[5]}" = harness/unit/survivor-x-1-y/ ]
}
