#!/usr/bin/env bats
# Checkpoints and replays (handoff 2026-12-06, section 9): skills/framer-run/checkpoint.sh,
# replay/replay.sh and replay/checks.sh, on a small working repo.

setup() {
  RIG="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  CK="$RIG/skills/framer-run/checkpoint.sh"
  RP="$RIG/replay/replay.sh"
  T=$BATS_TEST_TMPDIR
  export CK_HOME=$T/ck HOME=$T/home
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  mkdir -p "$HOME"
}

# A working repo at $T/$1 with a venv whose path file and editable finder
# name its own sut/, a symlink to its own path, and 3 merges on main.
make_repo() {
  W=$T/$1
  mkdir -p "$W/sut/pkg" "$W/.framer/logs/mutation/inc" "$W/harness"
  git init -q -b main "$W"
  echo 'X = 1' > "$W/sut/pkg/__init__.py"
  printf '/.framer/\n/.venv/\n' > "$W/.gitignore"
  git -C "$W" add -A && git -C "$W" commit -qm init
  local i
  for i in 1 2 3; do
    git -C "$W" checkout -q -b "bead/b$i"
    echo "def test_$i(): pass" > "$W/harness/test_$i.py"
    git -C "$W" add -A && git -C "$W" commit -qm "b$i"
    git -C "$W" checkout -q main
    git -C "$W" merge -q --no-ff -m "Merge b$i: test $i" "bead/b$i"
  done
  python3 -m venv --without-pip "$W/.venv"
  local site
  site=$("$W/.venv/bin/python" -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])')
  echo "$W/sut" > "$site/pkg.pth"
  printf 'MAPPING = {%s: %s}\n' "'pkg'" "'$W/sut/pkg'" > "$site/__editable___pkg_0_1_finder.py"
  ln -s "$W/sut" "$W/sut-link"
  printf 'BUILD_START=1000\nCHECK_STOP=75\n' > "$W/.framer/run.env"
  echo "RIG_COMMIT=abc1234" > "$W/.framer/rig.env"
  echo "root is $W, and $W-other stays" > "$W/.framer/notes.txt"
  printf '1\ts1\tb1\t1600\t-\t1601\n2\ts2\tb2\t2200\t-\t2201\n3\ts3\tb3\t3400\t-\t3401\n' > "$W/.framer/logs/mutation/inc/merges.tsv"
  printf 'm1\tf\t1\tkilled\tx\ty\t1\nm2\tf\t2\tsurvived\tx\ty\t2\nm3\tf\t3\tkilled\tx\ty\t3\n' > "$W/.framer/logs/mutation/inc/state.tsv"
  echo "gain" > "$W/.framer/gain.md"
}

@test "save then restore: the copy names only itself, imports its own sut, and its clock reads T" {
  make_repo w
  run bash "$CK" save e c1 "$W" --point after-wrap --t 40 --note hi
  [ "$status" -eq 0 ]
  [[ $output == *"saved e/c1 at after-wrap, T+40"* ]]
  run bash "$CK" restore e c1 "$T/r"
  [ "$status" -eq 0 ]
  [[ $output == *"pkg imports from sut/pkg/__init__.py"* ]]
  ! grep -rIqF "$W/" "$T/r" --exclude-dir=objects
  [ "$(readlink "$T/r/sut-link")" = "$T/r/sut" ]
  grep -qx "root is $T/r, and $W-other stays" "$T/r/.framer/notes.txt"
  bs=$(sed -n 's/^BUILD_START=//p' "$T/r/.framer/run.env" | tail -n 1)
  (( $(date +%s) - bs >= 2400 && $(date +%s) - bs < 2460 ))
  grep -q '^REPLAY_POINT=after-wrap$' "$T/r/.framer/replay.env"
  [ "$(git -C "$T/r" log --merges --oneline main | wc -l)" -eq 3 ]
}

@test "restore refuses a DEST that exists, and a path file that points outside the copy" {
  make_repo w
  bash "$CK" save e c1 "$W" --point after-wrap --t 1
  mkdir "$T/there"
  run bash "$CK" restore e c1 "$T/there"
  [ "$status" -eq 1 ]
  [[ $output == *"exists"* ]]
  site=$("$W/.venv/bin/python" -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])')
  echo "/elsewhere/sut" > "$site/zz.pth"
  bash "$CK" save e c2 "$W" --point after-wrap --t 1
  run bash "$CK" restore e c2 "$T/r2"
  [ "$status" -eq 1 ]
  [[ $output == *"names /elsewhere/sut, outside"* ]]
}

@test "save refuses a name that exists, and a repo with no .framer" {
  make_repo w
  bash "$CK" save e c1 "$W" --point p --t 1
  run bash "$CK" save e c1 "$W" --point p --t 1
  [ "$status" -eq 1 ]
  [[ $output == *"exists"* ]]
  mkdir -p "$T/plain" && git init -q "$T/plain"
  run bash "$CK" save e c3 "$T/plain" --point p --t 1
  [ "$status" -eq 1 ]
  [[ $output == *"isn't a working repo"* ]]
}

@test "derive rewinds main to merge K, keeps mutation jobs before K, clocks T at merge K and drops wrap output" {
  make_repo w
  # Run 11 committed cover-run only at wrap, though recon wrote it.
  echo "pytest x" > "$W/.framer/cover-run"
  git -C "$W" add -f .framer/cover-run && git -C "$W" commit -qm "record wrap"
  printf '1\tmerge\tt::a\twhy\n2\tmerge\tt::b\twhy\n' > "$W/.framer/logs/mutation/inc/deselects.tsv"
  bash "$CK" save e full "$W" --point after-wrap --t 50
  run bash "$CK" derive e full m2 --at-merge 2
  [ "$status" -eq 0 ]
  [[ $output == *"saved e/m2 at merge-2-pending, T+20"* ]]
  bash "$CK" restore e m2 "$T/r"
  [ "$(git -C "$T/r" log --merges --oneline main | wc -l)" -eq 2 ]
  [ -f "$T/r/harness/test_2.py" ] && [ ! -f "$T/r/harness/test_3.py" ]
  [ "$(cut -f1 "$T/r/.framer/logs/mutation/inc/merges.tsv")" = 1 ]
  [ "$(cut -f1 "$T/r/.framer/logs/mutation/inc/state.tsv")" = m1 ]
  [ ! -e "$T/r/.framer/gain.md" ]
  [ "$(cat "$T/r/.framer/cover-run")" = "pytest x" ]
  [ "$(cut -f1 "$T/r/.framer/logs/mutation/inc/deselects.tsv")" = 1 ]
  grep -q '^DERIVED_FROM=full$' "$CK_HOME/e/m2/meta.env"
  [ ! -e "$CK_HOME/e/.derive-m2-"* ]
}

@test "list shows each checkpoint, and drop removes one by its files" {
  make_repo w
  bash "$CK" save e c1 "$W" --point after-wrap --t 5 --note "first one"
  run bash "$CK" list e
  [[ $output == *"c1"*"after-wrap"*"T+5"*"abc1234"*"first one"* ]]
  run bash "$CK" drop e c1
  [ "$status" -eq 0 ]
  [ ! -e "$CK_HOME/e/c1" ]
  run bash "$CK" drop e c1
  [ "$status" -eq 1 ]
}

# An env whose expectations sit in a temporary copy of the rig's replay/.
replay_env() {
  R2=$T/rig
  mkdir -p "$R2/replay/e" "$R2/skills" "$R2/agents"
  cp "$RIG/replay/"*.sh "$R2/replay/"
  mkdir -p "$R2/skills/framer-run" && cp "$CK" "$R2/skills/framer-run/"
  echo "# a skill" > "$R2/skills/marker.md"
  printf '%s\n' "$@" > "$R2/replay/e/expect.tsv"
}

@test "replay none: checks the expectations for the checkpoint's own point, and fails on one" {
  make_repo w
  bash "$CK" save e c1 "$W" --point after-wrap --t 5
  replay_env "after-wrap	gain	gain.md exists	file_has .framer/gain.md gain" \
    "after-wrap	trace	a trace table exists	file_has harness/trace.tsv verdict" \
    "merge-*	mutation	not this point	false"
  run bash "$R2/replay/replay.sh" e --from c1 --stage none --dest "$T/r"
  [ "$status" -eq 1 ]
  [[ $output == *"PASS  gain      gain.md exists: gain"* ]]
  [[ $output == *"FAIL  trace     a trace table exists: no line matching verdict in harness/trace.tsv"* ]]
  [[ $output != *"not this point"* ]]
  [[ $output == *"1 passed, 1 failed"* ]]
  grep -q '| FAIL | trace |' "$T/r/.framer/replay-report.md"
  [ -f "$T/r/.claude/skills/marker.md" ]
}

@test "replay --subsystem runs only that subsystem's checks, and passes when they do" {
  make_repo w
  bash "$CK" save e c1 "$W" --point after-wrap --t 5
  replay_env "after-wrap	gain	gain.md exists	file_has .framer/gain.md gain" \
    "after-wrap	trace	a trace table exists	file_has harness/trace.tsv verdict"
  run bash "$R2/replay/replay.sh" e --from c1 --stage none --subsystem gain --dest "$T/r"
  [ "$status" -eq 0 ]
  [[ $output == *"1 passed, 0 failed"* ]]
}

@test "replay: an unknown checkpoint or stage can't start" {
  replay_env "after-wrap	gain	x	true"
  run bash "$R2/replay/replay.sh" e --from nope --stage none
  [ "$status" -eq 2 ]
  [[ $output == *"no checkpoint e/nope"* ]]
  run bash "$R2/replay/replay.sh" e --from nope --stage bogus
  [ "$status" -eq 2 ]
  [[ $output == *"no stage 'bogus'"* ]]
}

# checks.sh against hand-made files.
chk() { ROOT=$T/w run bash -c ". '$RIG/replay/checks.sh'; $1"; }

@test "checks: coverage and mutation read their own sections of gain.md" {
  mkdir -p "$T/w/.framer"
  cat > "$T/w/.framer/gain.md" <<'MD'
| After: both | 1093 of 2419 | 45.2% |

## Per risk module

| `sut/a/android_handler.py` | 47 of 501, 9.4% | 214, 42.7% | 214, 42.7% | +167 |

## Mutation on the risk modules

| `sut/a/android_handler.py` | 2126 | 0, 0.0% | 166, 7.8% | +166 |
MD
  chk "cov_after_between 44 48"
  [ "$status" -eq 0 ] && [ "$output" = "line coverage after: 45.2%" ]
  chk "cov_after_between 46 48"
  [ "$status" -eq 1 ]
  chk "mut_module_ge android_handler.py 15"
  [ "$status" -eq 1 ] && [ "$output" = "android_handler.py killed after: 7.8%" ]
  chk "mut_module_ge ios_handler.py 1"
  [ "$status" -eq 1 ] && [[ $output == "no mutation row"* ]]
}

@test "checks: a missing file never passes" {
  mkdir -p "$T/w/.framer"
  for c in "cov_after_between 0 100" "gain_has_after_score" "gain_after_wrap_mutation" \
    "trace_verdict_is t keep" "trace_unique_ge t 0" "mutinc_preflight_passed"; do
    chk "$c"
    [ "$status" -eq 1 ] || { echo "$c passed on nothing"; return 1; }
  done
}

@test "checks: trace verdicts and unique kills by test name, and deselects by pattern" {
  mkdir -p "$T/w/.framer/logs/mutation/inc" "$T/w/harness"
  printf 'file\ttest\tunique_kills\tverdict\nh.py\ttest_a\t2\tkeep\nh.py\ttest_b\t0\tredundant\n' > "$T/w/harness/trace.tsv"
  chk "trace_verdict_is test_a keep"; [ "$status" -eq 0 ]
  chk "trace_verdict_is test_b keep"; [ "$status" -eq 1 ] && [ "$output" = "test_b: redundant" ]
  chk "trace_unique_ge test_a 1"; [ "$status" -eq 0 ]
  chk "trace_unique_ge test_b 1"; [ "$status" -eq 1 ]
  printf '10\tmerge\tharness/e2e/test_android_export.py::t\twhy\n' > "$T/w/.framer/logs/mutation/inc/deselects.tsv"
  chk "never_deselected test_android_export"; [ "$status" -eq 1 ]
  chk "never_deselected test_other"; [ "$status" -eq 0 ]
}

@test "restore of a state from before the build moves RUN_START only, and invents no BUILD_START" {
  make_repo w
  printf 'RUN_START=%s\nCHECK_STOP=75\n' "$(( $(date +%s) - 600 ))" > "$W/.framer/run.env"
  bash "$CK" save e pre "$W" --point after-recon --t 0
  bash "$CK" restore e pre "$T/r"
  ! grep -q '^BUILD_START=' "$T/r/.framer/run.env"
  ! grep -q '^PLAN_GO=' "$T/r/.framer/run.env"
  rs=$(sed -n 's/^RUN_START=//p' "$T/r/.framer/run.env" | tail -n 1)
  (( $(date +%s) - rs >= 590 && $(date +%s) - rs < 660 ))
}

@test "checks: in a replay, a deselect row from before the restore is the source run's history" {
  mkdir -p "$T/w/.framer/logs/mutation/inc"
  now=$(date +%s)
  printf 'REPLAY_START=%s\n' "$now" > "$T/w/.framer/replay.env"
  printf '10\tmerge\th/test_export.py::t\twhy\t.framer/logs/mutation/inc/run-%s-1\n' "$(( now - 900 ))" > "$T/w/.framer/logs/mutation/inc/deselects.tsv"
  chk "never_deselected test_export"; [ "$status" -eq 0 ]
  printf '25\twrap\th/test_export.py::t\twhy\t.framer/logs/mutation/inc/run-%s-1\n' "$(( now + 5 ))" >> "$T/w/.framer/logs/mutation/inc/deselects.tsv"
  chk "never_deselected test_export"; [ "$status" -eq 1 ]
  rm "$T/w/.framer/replay.env"
  printf '10\tmerge\th/test_export.py::t\twhy\t.framer/logs/mutation/inc/run-1-1\n' > "$T/w/.framer/logs/mutation/inc/deselects.tsv"
  chk "never_deselected test_export"; [ "$status" -eq 1 ]
}

@test "checks: explore_measured passes only when the tree marks each measure" {
  mkdir -p "$T/w/.framer/viewer/explore"
  chk "explore_measured covers kills"
  [ "$status" -eq 1 ]
  [[ $output == "no "* ]]
  echo '{"measured": {"covers": true, "kills": false}}' > "$T/w/.framer/viewer/explore/tree.json"
  chk "explore_measured covers kills"
  [ "$status" -eq 1 ]
  [ "$output" = "not measured: kills" ]
  echo '{"measured": {"covers": true, "kills": true}}' > "$T/w/.framer/viewer/explore/tree.json"
  chk "explore_measured covers kills"
  [ "$status" -eq 0 ]
  [ "$output" = "measured: covers kills" ]
}
