#!/usr/bin/env bash
# shellcheck disable=SC2016
# Re-run the commands recorded in profiles/browser.md and print one result
# line for each, to refresh the profile's command records. The sample runs
# one Playwright test in each of Python, Java and .NET against devbox's
# browsers. One record lets Java's browser install hang for 60 s on purpose,
# then kills what it left. Needs network the first time. Takes about 3
# minutes warm.
# usage: profiles/samples/browser/check.sh
# Commands are single-quoted on purpose: devbox expands them, not this script.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
unexpected=0

# Kill a Playwright install left by the timed-out Java run, and its test JVM.
kill_java_leftovers() {
  pkill -f "$here/sut/java/target/surefire" 2>/dev/null
  pkill -f 'playwright-java-[0-9]*/package/cli.js install' 2>/dev/null
}

# Stop the .NET build servers and anything the Java hang left.
cleanup() {
  kill_java_leftovers
  (cd "$here" && devbox run -- 'dotnet build-server shutdown' >/dev/null 2>&1)
}
trap cleanup EXIT

# report <command> <wanted exit> <exit> <ms> <output> [pattern]
# Prints the command, then its exit code, its time and the last output line
# that matches pattern, cut to 160 characters. Devbox chatter is skipped.
report() {
  local cmd=$1 want=$2 rc=$3 ms=$4 out=$5 pattern=${6:-.} line flag=""
  line=$(printf '%s\n' "$out" | tr '\r' '\n' | grep -v -e '^Info:' -e '^[[:space:]]*$' \
    -e '^Error: error running script' | grep -E -- "$pattern" | tail -n 1 | cut -c 1-160)
  if [[ $rc != "$want" ]]; then
    flag="  UNEXPECTED, wanted exit $want"
    unexpected=$((unexpected + 1))
  fi
  printf '%s\n  exit %s, %s ms: %s%s\n' "$cmd" "$rc" "$ms" "${line:-(no output)}" "$flag"
}

# in_sut <dir> <wanted exit> <command> [pattern]
# Runs a command from <dir>/sut inside <dir>'s devbox, as the profile says to.
in_sut() {
  local dir=$1 want=$2 cmd=$3 pattern=${4:-.} start out rc
  start=${EPOCHREALTIME/./}
  out=$(cd "$dir" && devbox run -- "cd sut && $cmd" 2>&1)
  rc=$?
  report "$cmd" "$want" "$rc" "$(((${EPOCHREALTIME/./} - start) / 1000))" "$out" "$pattern"
}

# at_root <dir> <wanted exit> <command> [pattern]
# Runs a command in <dir> outside devbox. Used for devbox's own commands.
at_root() {
  local dir=$1 want=$2 cmd=$3 pattern=${4:-.} start out rc
  start=${EPOCHREALTIME/./}
  out=$(cd "$dir" && bash -c "$cmd" 2>&1)
  rc=$?
  report "$cmd" "$want" "$rc" "$(((${EPOCHREALTIME/./} - start) / 1000))" "$out" "$pattern"
}

echo "== devbox"
at_root "$here" 0 'devbox install'
in_sut "$here" 0 'echo "$PLAYWRIGHT_BROWSERS_PATH" && ls "$PLAYWRIGHT_BROWSERS_PATH" | tr "\n" " "' 'chromium'
in_sut "$here" 0 'playwright --version'
in_sut "$here" 0 'echo "$PLAYWRIGHT_NODEJS_PATH" && node --version'

echo "== Python"
in_sut "$here" 0 'cd py && uv sync -q && uv run python -c "import importlib.metadata as m; print(m.version(\"playwright\"))"'
in_sut "$here" 0 'cd py && uv run pytest -q' 'passed|failed'
in_sut "$here" 0 'cd py && uv run pytest -q --browser firefox' 'passed|failed'
in_sut "$here" 0 'cd py && env -u PLAYWRIGHT_NODEJS_PATH uv run pytest -q' 'passed|failed'
in_sut "$here" 1 'cd py && PLAYWRIGHT_NODEJS_PATH=/nonexistent/node uv run pytest -q' 'Error|passed'
in_sut "$here" 0 'head -c 1000 "$(find ../.venv -path "*playwright/driver/node" -type f | head -1)" | grep -ao "/lib64/ld-linux[-a-z0-9_.]*"'
in_sut "$here" 1 'cd py && uvx --with pytest-playwright==0.10.0 --with playwright==1.65.2 pytest -q -p no:cacheprovider' "Executable doesn't exist|passed"

echo "== Java"
in_sut "$here" 0 'cd java && PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 mvn -B test' 'Tests run:'
in_sut "$here" 124 'cd java && timeout 60 mvn -B -q test' '.'
kill_java_leftovers

echo "== .NET"
in_sut "$here" 0 'cd dotnet && dotnet test' 'Passed!|Failed!'
in_sut "$here" 0 'cd dotnet && env -u PLAYWRIGHT_NODEJS_PATH dotnet test --no-build' 'Passed!|Failed!'
in_sut "$here" 127 'cd dotnet && pwsh bin/Debug/net10.0/playwright.ps1 install' 'not found'
in_sut "$here" 0 'cd dotnet && du -sh bin/Debug/net10.0/.playwright'

echo "== all three with no host PATH"
at_root "$here" 0 'devbox run --pure -- "cd sut/py && uv run pytest -q 2>&1 | tail -1 && cd ../java && PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 mvn -B -q test && echo java ok && cd ../dotnet && dotnet test --no-build 2>&1 | grep Passed"' 'Passed!|passed|java ok'

echo "== $unexpected unexpected"
((unexpected == 0))
