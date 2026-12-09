#!/usr/bin/env bats
# issues.sh reads public issues and PRs for the docs lane under a call cap,
# with no credentials, and skips when offline (testFramer-own.112). A fake
# curl on PATH stands in for GitHub and records its arguments and env.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  ISSUES="$REPO/skills/framer-recon/issues.sh"
  BIN="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$BIN"
  export ISSUE_LOG="$BATS_TEST_TMPDIR/issues.calls"
  export FAKE_ARGS="$BATS_TEST_TMPDIR/curl.args"
  cat > "$BIN/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$FAKE_ARGS"
env | grep -E '^(GITHUB_TOKEN|GH_TOKEN)=' >> "$FAKE_ARGS"
[[ -n ${FAKE_OFFLINE:-} ]] && { echo "curl: (6) Could not resolve host" >&2; exit 6; }
out=""
while [[ $# -gt 0 ]]; do [[ $1 == -o ]] && out=$2; shift; done
printf '%s' "${FAKE_BODY:-[]}" > "$out"
printf '%s' "${FAKE_CODE:-200}"
EOF
  chmod +x "$BIN/curl"
  export PATH="$BIN:$PATH"
}

@test "usage: a bad command or repo exits 2" {
  run bash "$ISSUES" frob o/r
  [ "$status" -eq 2 ]
  run bash "$ISSUES" list 'not a repo'
  [ "$status" -eq 2 ]
}

@test "list: one call, issues and PRs labeled, logged" {
  export FAKE_BODY='[{"number":7,"state":"closed","title":"Exit code with -skip-bad","html_url":"https://github.com/o/r/issues/7"},{"number":9,"state":"open","title":"Fix it","html_url":"https://github.com/o/r/pull/9","pull_request":{}}]'
  run bash "$ISSUES" list o/r
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "#7 closed issue Exit code with -skip-bad https://github.com/o/r/issues/7" ]
  [ "${lines[1]}" = "#9 open pr Fix it https://github.com/o/r/pull/9" ]
  [ "$(grep -c '^call ' "$ISSUE_LOG")" -eq 1 ]
  grep -q 'repos/o/r/issues?state=all' "$FAKE_ARGS"
}

@test "credentials: no token reaches curl, and -q skips .curlrc" {
  export GITHUB_TOKEN=secret1 GH_TOKEN=secret2
  run bash "$ISSUES" list o/r
  [ "$status" -eq 0 ]
  ! grep -q secret "$FAKE_ARGS"
  [ "$(head -1 "$FAKE_ARGS")" = "-q" ]
  ! grep -qi 'authorization' "$FAKE_ARGS"
}

@test "cap: past ISSUE_CALLS every call skips without calling" {
  export ISSUE_CALLS=2
  bash "$ISSUES" list o/r
  bash "$ISSUES" search o/r skip bad
  rm -f "$FAKE_ARGS"
  run bash "$ISSUES" show o/r 7
  [ "$status" -eq 0 ]
  [ "$output" = "issues: skipped, cap of 2 calls reached" ]
  [ ! -e "$FAKE_ARGS" ]
}

@test "cap: the default is 20, and 0 skips at once" {
  for i in $(seq 1 20); do echo "call x" >> "$ISSUE_LOG"; done
  run bash "$ISSUES" list o/r
  [ "$output" = "issues: skipped, cap of 20 calls reached" ]
  : > "$ISSUE_LOG"
  ISSUE_CALLS=0 run bash "$ISSUES" list o/r
  [ "$output" = "issues: skipped, ISSUE_CALLS=0" ]
}

@test "offline: a failed connection skips, and later calls skip without trying" {
  FAKE_OFFLINE=1 run bash "$ISSUES" list o/r
  [ "$status" -eq 0 ]
  [[ $output == "issues: skipped, offline"* ]]
  rm -f "$FAKE_ARGS"
  run bash "$ISSUES" search o/r exit code
  [ "$status" -eq 0 ]
  [ "$output" = "issues: skipped, offline earlier in this lane" ]
  [ ! -e "$FAKE_ARGS" ]
}

@test "rate limit: a 403 stops the lane's calls" {
  FAKE_CODE=403 run bash "$ISSUES" list o/r
  [ "$output" = "issues: skipped, rate limited (HTTP 403)" ]
  run bash "$ISSUES" list o/r
  [ "$output" = "issues: skipped, rate limited earlier in this lane" ]
}

@test "search and show: words go in the query, show prints the body" {
  export FAKE_BODY='{"items":[{"number":3,"state":"open","title":"skip-bad exits 1","html_url":"u"}]}'
  run bash "$ISSUES" search o/r 'skip-bad exit; rm -rf'
  [ "$status" -eq 0 ]
  [ "$output" = "#3 open issue skip-bad exits 1 u" ]
  grep -q 'q=repo:o/r+skip-bad+exit+rm+-rf' "$FAKE_ARGS"
  export FAKE_BODY='{"number":3,"state":"open","title":"t","html_url":"u","body":"It should exit 0."}'
  run bash "$ISSUES" show o/r 3
  [ "${lines[1]}" = "It should exit 0." ]
}
