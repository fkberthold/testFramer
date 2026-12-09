#!/usr/bin/env bats
# hotspots.sh ranks the SUT's code files by what its git history says about
# them: bug-fix commits first, then churn (testFramer-own.94).

setup() {
  H="$BATS_TEST_DIRNAME/hotspots.sh"
  R="$BATS_TEST_TMPDIR/repo"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  git init -q -b main "$R"
  n=0
}

# commit <author> <message> <file>...: change each file and commit, a day apart.
commit() {
  local who=$1 msg=$2 f
  shift 2
  for f in "$@"; do
    mkdir -p "$R/$(dirname "$f")"
    echo "$n $msg" >> "$R/$f"
  done
  n=$((n + 1))
  git -C "$R" add -A
  GIT_AUTHOR_DATE="2026-01-$(printf %02d $((n % 28 + 1)))T12:00:00Z" GIT_COMMITTER_DATE="2026-01-$(printf %02d $((n % 28 + 1)))T12:00:00Z" \
    git -C "$R" -c user.name="$who" -c user.email="$who@x" commit -q -m "$msg"
}

@test "fix commits rank a file above one with more churn" {
  commit dev "Start" app/orders.py app/money.py tests/test_money.py README.md
  commit dev "Format money" app/money.py
  commit dev "Round money" app/money.py
  commit dev "Fix the order total" app/orders.py
  run bash "$H" "$R" sut
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'# rank\tpath\tfixes\tuntested\tchurn\trecent\tlast' ]
  [ "${lines[1]}" = $'1\tsut/app/orders.py\t1\t1\t2\t2\t2026-01-05' ]
  [ "${lines[2]}" = $'2\tsut/app/money.py\t0\t2\t3\t3\t2026-01-04' ]
  [ "${#lines[@]}" -eq 3 ]
}

@test "with no fix words, churn decides, and tests, docs and config are left out" {
  commit dev "Start" kiosk/orders.py kiosk/app.py tests/test_app.py docs/api.md pyproject.toml uv.lock
  commit dev "Take a quantity" kiosk/orders.py docs/api.md
  commit dev "Cap the quantity" kiosk/orders.py
  run bash "$H" "$R"
  [ "$status" -eq 0 ]
  [[ ${lines[1]} == $'1\tkiosk/orders.py\t0\t2\t3\t'* ]]
  [[ ${lines[2]} == $'2\tkiosk/app.py\t0\t0\t1\t'* ]]
  [ "${#lines[@]}" -eq 3 ]
}

@test "bot and dependency commits don't count" {
  commit dev "Start" src/a.go src/b.go
  commit "renovate[bot]" "Fix everything" src/a.go
  commit dev "Lock file maintenance" src/a.go
  commit dev "Update all dependencies (#12)" src/a.go
  commit dev "Fix b" src/b.go
  run bash "$H" "$R"
  [[ ${lines[1]} == $'1\tsrc/b.go\t1\t2\t2\t'* ]]
  [[ ${lines[2]} == $'2\tsrc/a.go\t0\t1\t1\t'* ]]
}

@test "a merged branch counts once, with its fix word from the merge message" {
  commit dev "Start" lib/core.py lib/util.py
  git -C "$R" checkout -q -b fix-1495-restart
  commit dev "Try one thing" lib/core.py
  commit dev "Try another" lib/core.py tests/test_core.py
  git -C "$R" checkout -q main
  commit dev "Tidy util" lib/util.py
  GIT_AUTHOR_DATE=2026-02-01T12:00:00Z GIT_COMMITTER_DATE=2026-02-01T12:00:00Z \
    git -C "$R" -c user.name=dev -c user.email=dev@x merge -q --no-ff -m "Merge pull request #7 from org/fix-1495-restart" fix-1495-restart
  run bash "$H" "$R"
  # one unit for the merge: core.py has 1 fix, 2 changes, and the fix touched a test
  [ "${lines[1]}" = $'1\tlib/core.py\t1\t1\t2\t2\t2026-02-01' ]
  [[ ${lines[2]} == $'2\tlib/util.py\t0\t2\t2\t'* ]]
}

@test "the PR number in a merge message isn't an issue reference" {
  commit dev "Start" a.py b.py
  git -C "$R" checkout -q -b feature
  commit dev "Add a thing" a.py
  git -C "$R" checkout -q main
  git -C "$R" -c user.name=dev -c user.email=dev@x merge -q --no-ff -m "Merge pull request #9 from org/feature" feature
  commit dev "Handle empty input, closes #4" b.py
  run bash "$H" "$R"
  [[ ${lines[1]} == $'1\tb.py\t1\t'* ]]
  [[ ${lines[2]} == $'2\ta.py\t0\t'* ]]
}

@test "recent counts the year before the last commit, and a deleted file is gone" {
  commit dev "Start" old.rb new.rb gone.rb
  git -C "$R" rm -q gone.rb
  GIT_AUTHOR_DATE=2025-01-01T12:00:00Z GIT_COMMITTER_DATE=2025-01-01T12:00:00Z \
    git -C "$R" -c user.name=dev -c user.email=dev@x commit -q -m "Drop gone"
  for d in 2027-06-01 2027-06-02; do
    echo "$d" >> "$R/new.rb"
    git -C "$R" add -A
    GIT_AUTHOR_DATE=${d}T12:00:00Z GIT_COMMITTER_DATE=${d}T12:00:00Z \
      git -C "$R" -c user.name=dev -c user.email=dev@x commit -q -m "Grow new"
  done
  run bash "$H" "$R"
  [ "${lines[1]}" = $'1\tnew.rb\t0\t3\t3\t2\t2027-06-02' ]
  [ "${lines[2]}" = $'2\told.rb\t0\t1\t1\t0\t2026-01-02' ]
  [ "${#lines[@]}" -eq 3 ]
}

@test "with equal fixes, a file changed without its tests ranks above one with more churn" {
  commit dev "Start" src/range.ts src/index.ts test/range.test.ts
  commit dev "Add union" src/index.ts src/ops.ts test/ops.test.ts
  commit dev "Add subtract" src/index.ts src/ops.ts test/ops.test.ts
  commit dev "Normalize in one pass" src/range.ts
  run bash "$H" "$R"
  [[ ${lines[1]} == $'1\tsrc/range.ts\t0\t1\t2\t'* ]]
  [[ ${lines[2]} == $'2\tsrc/index.ts\t0\t0\t3\t'* ]]
}

@test "HOTSPOTS_MAX caps the rows" {
  commit dev "Start" a.py b.py c.py
  HOTSPOTS_MAX=2 run bash "$H" "$R"
  [ "${#lines[@]}" -eq 3 ]
}

@test "a repo with no commits or a bad path fails with a message" {
  run bash "$H" "$R"
  [ "$status" -eq 1 ]
  [[ $output == *"no history"* ]]
  run bash "$H" "$BATS_TEST_TMPDIR/nope"
  [ "$status" -eq 1 ]
  run bash "$H"
  [ "$status" -eq 2 ]
}

@test "a blobless clone fetches no blobs" {
  commit dev "Start" a.py b.py
  commit dev "Fix a" a.py
  git -C "$R" mv b.py c.py
  commit dev "Move b" c.py
  git -C "$R" config uploadpack.allowFilter true
  git clone -q --filter=blob:none --no-checkout "file://$R" "$BATS_TEST_TMPDIR/clone"
  before=$(git -C "$BATS_TEST_TMPDIR/clone" count-objects -v | sed -n 's/^in-pack: //p')
  run bash "$H" "$BATS_TEST_TMPDIR/clone"
  [ "$status" -eq 0 ]
  [[ ${lines[1]} == $'1\ta.py\t1\t'* ]]
  after=$(git -C "$BATS_TEST_TMPDIR/clone" count-objects -v | sed -n 's/^in-pack: //p')
  [ "$before" = "$after" ]
}
