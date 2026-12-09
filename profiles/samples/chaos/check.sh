#!/usr/bin/env bash
# shellcheck disable=SC2016
# Re-run the commands recorded in profiles/chaos.md and print one result line
# for each, to refresh the profile's command records. It starts the sample's
# upstream service on port 8401 and toxiproxy-server on 8474, and a
# PostgreSQL container on 5547, and stops all three on exit. Needs Docker.
# Takes about 30 seconds.
# usage: profiles/samples/chaos/check.sh
# Commands are single-quoted on purpose: devbox expands them, not this script.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
scratch=$(mktemp -d)
unexpected=0

# Stop the background services and the container, then remove the temp dir.
cleanup() {
  local f
  for f in "$scratch"/*.pid; do
    [[ -s $f ]] && kill -CONT "$(cat "$f")" 2>/dev/null && kill "$(cat "$f")" 2>/dev/null
  done
  docker rm -f chaos-pg >/dev/null 2>&1
  rm -rf "$scratch"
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

# start_bg <name> <command>: runs a long-lived command inside devbox from sut/
# and writes its pid to $scratch/<name>.pid.
start_bg() {
  (cd "$here" && devbox run -- "cd sut && echo \$\$ > $scratch/$1.pid && exec $2" \
    >"$scratch/$1.log" 2>&1 &)
}
# wait_for <url>: polls until the URL answers, for up to 20 seconds.
wait_for() {
  local _
  for _ in $(seq 1 100); do
    curl -s -o /dev/null "$1" && return 0
    sleep 0.2
  done
  return 1
}

direct=http://127.0.0.1:8401/rate/EUR
proxied=http://127.0.0.1:26401/rate/EUR
pg='host=127.0.0.1 port=5547 user=postgres connect_timeout=3'

echo "== start the upstream and toxiproxy-server"
at_root "$here" 0 'devbox install'
start_bg upstream 'python upstream.py 8401'
start_bg toxiproxy 'toxiproxy-server -host 127.0.0.1 -port 8474'
wait_for $direct && wait_for http://127.0.0.1:8474/version
in_sut "$here" 0 'toxiproxy-cli --version && toxiproxy-server -version' 'version'

echo "== toxiproxy"
in_sut "$here" 0 'toxiproxy-cli create -l 127.0.0.1:26401 -u 127.0.0.1:8401 rates' 'Created'
in_sut "$here" 0 "python client.py $proxied"
in_sut "$here" 0 "toxiproxy-cli toxic add -t latency -a latency=1000 rates && python client.py $proxied" 'ok|Error'
in_sut "$here" 1 "toxiproxy-cli toxic remove -n latency_downstream rates && toxiproxy-cli toxic add -t latency -a latency=3000 rates && python client.py $proxied" 'Error|ok'
in_sut "$here" 1 "toxiproxy-cli toxic remove -n latency_downstream rates && toxiproxy-cli toxic add -t timeout -a timeout=0 rates && python client.py $proxied" 'Error|ok|Disconnected'
in_sut "$here" 1 "curl -s -X POST http://127.0.0.1:8474/reset && toxiproxy-cli toxic add -t timeout -a timeout=0 -u rates && python client.py $proxied" 'Error|ok'
in_sut "$here" 1 "curl -s -X POST http://127.0.0.1:8474/reset && toxiproxy-cli toxic add -t reset_peer -a timeout=0 rates && python client.py $proxied" 'Error|ok'
in_sut "$here" 0 "curl -s -X POST http://127.0.0.1:8474/reset && toxiproxy-cli toxic add -t limit_data -a bytes=50 rates && python client.py $proxied" 'ok|Error'
in_sut "$here" 1 "curl -s -X POST http://127.0.0.1:8474/reset && toxiproxy-cli toggle rates && python client.py $proxied" 'Error|ok'
in_sut "$here" 0 "toxiproxy-cli toggle rates && toxiproxy-cli toxic add -t latency -a latency=1000 --tox 0.5 rates && for i in 1 2 3 4 5 6 7 8; do python client.py $proxied; done | sort | uniq -c | tr -s \" \" | tr \"\\n\" \";\"" 'ok'
in_sut "$here" 0 'curl -s -X POST http://127.0.0.1:8474/reset && toxiproxy-cli list' 'rates'

echo "== process signals on the upstream"
up=$(cat "$scratch/upstream.pid")
in_sut "$here" 1 "kill -STOP $up && python client.py $direct" 'Error|ok'
in_sut "$here" 0 "kill -CONT $up && python client.py $direct"
in_sut "$here" 1 "kill -KILL $up; sleep 0.2; python client.py $direct" 'Error|ok'

echo "== a PostgreSQL container under a client"
in_sut "$here" 0 "docker run -d --rm --name chaos-pg -p 127.0.0.1:5547:5432 -e POSTGRES_HOST_AUTH_METHOD=trust postgres:15-alpine >/dev/null && until pg_isready -q -h 127.0.0.1 -p 5547; do sleep 0.1; done && psql \"$pg\" -Atc \"select 1\""
in_sut "$here" 2 "docker pause chaos-pg >/dev/null && psql \"$pg\" -Atc \"select 1\"" 'timeout|error'
in_sut "$here" 0 "docker unpause chaos-pg >/dev/null && psql \"$pg\" -Atc \"select 1\""
in_sut "$here" 2 "psql \"$pg\" -Atc \"select pg_sleep(3)\" & sleep 1; docker kill chaos-pg >/dev/null; wait \$!" 'lost|terminated|closed'
in_sut "$here" 2 "psql \"$pg\" -Atc \"select 1\"" 'refused|running'
in_sut "$here" 0 'docker ps -aq --filter name=chaos-pg | wc -l'

echo "== $unexpected unexpected"
((unexpected == 0))
