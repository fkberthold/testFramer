#!/usr/bin/env bash
# shellcheck disable=SC2016
# Re-run the commands recorded in profiles/data.md and print one result line
# for each, to refresh the profile's command records. PostgreSQL runs twice:
# from devbox's package as a devbox service, on a copy so it starts with an
# empty data dir, and from Docker. Needs Docker. Takes about 1 minute.
# usage: profiles/samples/data/check.sh
# Commands are single-quoted on purpose: devbox expands them, not this script.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
scratch=$(mktemp -d)
unexpected=0

# Stop the copy's PostgreSQL service and the container, then remove the copy.
cleanup() {
  [[ -d $scratch/pg ]] && (cd "$scratch/pg" && devbox services stop >/dev/null 2>&1)
  docker rm -f data-pg >/dev/null 2>&1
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

dock='-h 127.0.0.1 -p 5546'

echo "== devbox PostgreSQL, on a copy with an empty data dir"
p=$scratch/pg
mkdir -p "$p"
cp "$here/devbox.json" "$here/devbox.lock" "$p/"
cp -r "$here/sut" "$p/"
at_root "$p" 0 'devbox install'
in_sut "$p" 0 'echo "PGDATA=$PGDATA PGHOST=$PGHOST PGPORT=$PGPORT"'
in_sut "$p" 0 'initdb -U postgres --auth=trust >/dev/null && echo initialized'
at_root "$p" 0 'devbox services up -b' 'Starting|running'
in_sut "$p" 0 'until pg_isready -q; do sleep 0.1; done; pg_isready'
in_sut "$p" 0 'createdb tally && psql -q -v ON_ERROR_STOP=1 -d tally -f db/schema.sql -f db/seed.sql && psql -Atd tally -c "select count(*), sum(cents) from payments"'
in_sut "$p" 1 'psql -q -v ON_ERROR_STOP=1 -d tally -c "TRUNCATE people"' 'ERROR|HINT'
in_sut "$p" 3 'psql -q -v ON_ERROR_STOP=1 -d tally -c "TRUNCATE payments, people CASCADE" -f db/seed.sql' 'ERROR|DETAIL'
in_sut "$p" 0 'psql -q -d tally -c "TRUNCATE payments, people CASCADE" -f db/seed.sql' 'ERROR|DETAIL'
in_sut "$p" 0 'psql -q -v ON_ERROR_STOP=1 -d tally -c "TRUNCATE payments, people RESTART IDENTITY CASCADE" -f db/seed.sql && psql -Atd tally -c "select min(id), count(*) from people"'
in_sut "$p" 0 'createdb -T tally tally_test && psql -Atd tally_test -c "select count(*) from payments"'
in_sut "$p" 0 'dropdb --force tally_test && echo dropped'
in_sut "$p" 0 'psql -d tally -c "select pg_sleep(2)" >/dev/null & sleep 0.5; createdb -T tally tally_busy && echo created'
in_sut "$p" 1 'psql -d tally -c "select pg_sleep(7)" >/dev/null & sleep 0.5; createdb -T tally tally_busy2' 'being accessed|ERROR'
in_sut "$p" 0 'psql -Atd tally -c "BEGIN; DELETE FROM payments; SELECT count(*) FROM payments; ROLLBACK;" -c "select count(*) from payments" | tr "\n" " "'
in_sut "$p" 0 'pg_dump -Fc -d tally -f tally.dump && wc -c < tally.dump'
in_sut "$p" 0 'pg_restore --clean --if-exists -d tally tally.dump && psql -Atd tally -c "select count(*) from payments"'
in_sut "$p" 0 'psql -q -v ON_ERROR_STOP=1 -d tally -c "DROP SCHEMA public CASCADE; CREATE SCHEMA public" -f db/schema.sql -f db/seed.sql 2>&1 && psql -Atd tally -c "select count(*) from payments"'
at_root "$p" 0 'devbox services stop' 'stopped'

echo "== SQLite"
in_sut "$p" 0 'sqlite3 seeded.db < db/sqlite.sql && sqlite3 seeded.db "select count(*), sum(cents) from payments"'
in_sut "$p" 0 'cp seeded.db test.db && sqlite3 test.db "select count(*) from payments"'

echo "== PostgreSQL in Docker"
in_sut "$here" 0 "docker run -d --rm --name data-pg -p 127.0.0.1:5546:5432 -e POSTGRES_HOST_AUTH_METHOD=trust postgres:15-alpine >/dev/null && until pg_isready -q $dock; do sleep 0.1; done && psql $dock -Atc \"show server_version\""
in_sut "$here" 0 "docker rm -f data-pg >/dev/null && docker run -d --rm --name data-pg -p 127.0.0.1:5546:5432 --tmpfs /var/lib/postgresql/data -e POSTGRES_HOST_AUTH_METHOD=trust postgres:15-alpine >/dev/null && until pg_isready -q $dock; do sleep 0.1; done && psql -q $dock -f db/schema.sql -f db/seed.sql && psql $dock -Atc \"select count(*) from payments\""
in_sut "$here" 1 "docker restart data-pg >/dev/null && until pg_isready -q $dock; do sleep 0.1; done && psql $dock -Atc \"select count(*) from payments\"" 'does not exist'
in_sut "$here" 0 'docker rm -f data-pg >/dev/null && docker ps -aq --filter name=data-pg | wc -l'
in_sut "$here" 0 'docker image inspect postgres:15-alpine --format "{{.Size}}"'

echo "== $unexpected unexpected"
((unexpected == 0))
