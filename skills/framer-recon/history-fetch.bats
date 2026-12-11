#!/usr/bin/env bats
# history-fetch.sh fetches a GitHub SUT's issues and PRs on the host through
# the user's gh login, and writes one JSON file (testFramer-6w8.9). A stub gh
# answers from tests/fixtures/gh-stub/items.json, so no test reaches GitHub.

bats_require_minimum_version 1.5.0

setup() {
  F="$BATS_TEST_DIRNAME/history-fetch.sh"
  ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  unset FRAMER_SKIP_HISTORY
  export FRAMER_GH="$ROOT/tests/fixtures/gh-stub/gh" GH_STUB_LOG="$BATS_TEST_TMPDIR/gh.log"
  R="$BATS_TEST_TMPDIR/repo"
  bash "$ROOT/fixtures/build-history.sh" "$R" > /dev/null
  OUT="$BATS_TEST_TMPDIR/out/github.json"
}

nums() { jq -r '[.items[].number] | map(tostring) | join(" ")' "$OUT"; }
item() { jq -c --argjson n "$1" ".items[] | select(.number == \$n) | $2" "$OUT"; }

@test "fix commits' issues come first, then open and closed bugs, PR-closed issues and fix PRs" {
  run bash "$F" github.com/o/r "$OUT" "$R"
  [ "$status" -eq 0 ]
  [ "$output" = "history-fetch: 12 items (9 issues, 3 pull requests, 6 named by fix commits, 2 open bugs) in 6 calls, $OUT" ]
  [ "$(nums)" = "14 12 9 7 5 3 21 20 22 11 4 30" ]
  [ "$(item 3 .why)" = '["commit","bug"]' ]
  [ "$(item 12 '[.kind, .state, .closes, .why]')" = '["pr","merged",[11],["commit"]]' ]
  [ "$(item 11 .why)" = '["closed-by-pr"]' ]
  [ "$(item 20 '[.state, .why]')" = '["open",["bug"]]' ]
  [ "$(item 5 .why)" = '["commit","fix-pr"]' ]
  [ "$(jq -r .repo "$OUT")" = o/r ]
  grep -q 'labels=bug,regression' "$GH_STUB_LOG"
}

@test "bodies and comments are clipped, and only the first and maintainers' comments stay" {
  run bash "$F" github.com/o/r "$OUT" "$R"
  [ "$status" -eq 0 ]
  [ "$(item 7 '.body | length')" -eq 4010 ]
  [[ $(item 7 .body) == *'[clipped]"' ]]
  [ "$(item 3 '[.comments[].body]')" = '["same here","Confirmed, total() assumes one item."]' ]
}

@test "HISTORY_FETCH_MAX caps the items, fix commits' first" {
  HISTORY_FETCH_MAX=5 run bash "$F" github.com/o/r "$OUT" "$R"
  [ "$status" -eq 0 ]
  [ "$(nums)" = "14 12 9 7 5" ]
  grep -q 'numbers 14,12,9,7,5	' "$GH_STUB_LOG"
}

@test "with no git dir, the commit messages come from GitHub's history, a page at a time" {
  git -C "$R" log --format='%B%x1e' HEAD > "$BATS_TEST_TMPDIR/messages"
  export GH_STUB_MESSAGES="$BATS_TEST_TMPDIR/messages" GH_STUB_PAGE=4
  HISTORY_FETCH_PAGES=2 run bash "$F" https://github.com/o/r.git "$OUT"
  [ "$status" -eq 0 ]
  [ "$(grep -c '^history after=' "$GH_STUB_LOG")" -eq 2 ]
  # The newest 8 messages name 14, 12 and 9 in fix commits.
  [ "$(jq -c '[.items[] | select(.why | index("commit")) | .number]' "$OUT")" = '[14,12,9]' ]
}

@test "every GitHub form of the SUT and a local clone's origin name the same repo" {
  for s in https://github.com/o/r https://github.com/o/r.git git@github.com:o/r.git github.com/o/r/ o/r; do
    : > "$GH_STUB_LOG"
    run bash "$F" "$s" "$OUT" "$R"
    [ "$status" -eq 0 ]
    grep -q $'labels owner=o name=r\t' "$GH_STUB_LOG"
  done
  git -C "$R" remote add origin https://github.com/o/r.git
  : > "$GH_STUB_LOG"
  run bash "$F" "$R" "$OUT" "$R"
  [ "$status" -eq 0 ]
  grep -q $'labels owner=o name=r\t' "$GH_STUB_LOG"
}

@test "each reason to skip prints one line, exits 0 and writes nothing" {
  run bash "$F" "$R" "$OUT" "$R"
  [ "$output" = "history-fetch: skipped, $R isn't on GitHub" ]
  run bash "$F" https://gitlab.com/o/r "$OUT"
  [ "$output" = "history-fetch: skipped, https://gitlab.com/o/r isn't on GitHub" ]
  FRAMER_GH="$BATS_TEST_TMPDIR/no-gh" run bash "$F" o/r "$OUT"
  [ "$output" = "history-fetch: skipped, gh isn't installed" ]
  GH_STUB_AUTH=fail run bash "$F" o/r "$OUT"
  [ "$output" = "history-fetch: skipped, gh isn't logged in, or GitHub didn't answer: You are not logged into any GitHub hosts. To log in, run: gh auth login" ]
  GH_STUB_OFFLINE=1 run bash "$F" o/r "$OUT"
  [ "$output" = "history-fetch: skipped, GitHub didn't answer for o/r: error connecting to api.github.com" ]
  GH_STUB_NOREPO=1 run bash "$F" o/r "$OUT"
  [ "$output" = "history-fetch: skipped, GitHub has no repo o/r" ]
  FRAMER_SKIP_HISTORY=1 run bash "$F" o/r "$OUT"
  [ "$output" = "history-fetch: skipped, FRAMER_SKIP_HISTORY is set" ]
  [ "$status" -eq 0 ]
  [ ! -e "$OUT" ]
  run bash "$F" o/r
  [ "$status" -eq 2 ]
}

@test "the JSON holds no token from the environment" {
  GH_TOKEN=gho_framertesttoken run bash "$F" o/r "$OUT" "$R"
  [ "$status" -eq 0 ]
  ! grep -q gho_framertesttoken "$OUT"
}
