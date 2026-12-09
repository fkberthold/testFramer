#!/usr/bin/env bash
# shellcheck disable=SC2016
# Re-run the commands recorded in profiles/api.md and print one result line
# for each, to refresh the profile's command records. It stands up the
# sample's service on port 8765 first and stops it on exit. Needs network
# the first time, for uvx to fetch Schemathesis. Takes under a minute.
# usage: profiles/samples/api/check.sh
# Commands are single-quoted on purpose: devbox expands them, not this script.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
scratch=$(mktemp -d)
unexpected=0

# Stop the service, then remove the temp files and the tools' output.
cleanup() {
  [[ -s $scratch/server.pid ]] && kill "$(cat "$scratch/server.pid")" 2>/dev/null
  rm -rf "$scratch" "$here/sut/.schemathesis" "$here/sut/.hypothesis" "$here/sut/reports"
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

base=http://127.0.0.1:8765
st='uvx schemathesis@4.34.2'

echo "== stand up the service"
(cd "$here" && devbox run -- "cd sut && echo \$\$ > $scratch/server.pid && exec python app.py 8765" \
  >"$scratch/server.log" 2>&1 &)
for _ in $(seq 1 100); do
  curl -s -o /dev/null "$base/openapi.json" && break
  sleep 0.2
done
in_sut "$here" 0 "curl -s \"$base/split?total=10.00&people=3\""

echo "== Schemathesis"
in_sut "$here" 0 "$st --version" 'version'
in_sut "$here" 0 "uvx --offline schemathesis@4.34.2 --version" 'version'
in_sut "$here" 1 "$st run openapi.json --url $base --max-examples 50 --seed 1" 'ST[0-9]+|unique failure'
in_sut "$here" 1 "$st run openapi.json --url $base --continue-on-failure --seed 1" 'unique failures'
in_sut "$here" 1 "$st run openapi.json --url $base --continue-on-failure --seed 1" 'ST101 Server error: [0-9]+'
in_sut "$here" 1 "id=\$($st run openapi.json --url $base --continue-on-failure | grep -o \"st replay [A-Za-z0-9]*\" | head -1 | cut -d\" \" -f3 || true); $st replay \$id" 'curl -X|failed in'
in_sut "$here" 0 "$st run openapi.json --url $base --continue-on-failure --report junit --report-dir reports || true; grep -o \"<testsuite [^>]*\" reports/*.xml | grep -o \"failures=[^ ]* skipped=[^ ]* tests=[^ ]*\""

echo "== Hurl"
in_sut "$here" 0 'hurl --version' 'hurl'
in_sut "$here" 0 "hurl --test --variable base=$base split.hurl" 'Success|Failure'
in_sut "$here" 3 'hurl --test --variable base=http://127.0.0.1:8766 split.hurl' 'Failed files'
sed 's/"3.34"/"3.35"/' "$here/sut/split.hurl" >"$scratch/wrong.hurl"
in_sut "$here" 4 "hurl --test --variable base=$base $scratch/wrong.hurl" 'Failure|Failed files'

echo "== $unexpected unexpected"
((unexpected == 0))
