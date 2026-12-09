---
profile: data
kind: cross-language
origin: preset
checked: 2026-11-26
devbox: [postgresql@18.6, sqlite@3.53.3]
---
# Databases profile

Covers getting a test database up, seeding it and putting it back between
tests, for PostgreSQL and SQLite, whatever the SUT's language. It measures
each reset pattern on the same seed, so Frank can weigh them. Testcontainers
lives in the language profiles, since SUTs drive it from their own tests.
Network faults between the SUT and its database live in `chaos.md`.

Every record below ran on 2026-11-26 in `profiles/samples/data/` on a NixOS
host with devbox 0.17.2 and Docker 29.8.1. The sample's SUT is only a schema
and a seed: two tables with a foreign key, 100 people and 10,000 payments
that sum to 50,005,000. PostgreSQL ran two ways, from devbox's package as a
devbox service and from the `postgres:15-alpine` image. `check.sh` beside
the sample re-runs every record, the devbox server on a copy so it starts
with an empty data dir.

## Detection

| Signal | Means |
|---|---|
| `docker-compose.yml`, `compose.yaml` with a `postgres`, `mysql`, `mariadb`, `mongo` or `redis` image | the SUT's own way to stand up its database. Read the image tag and env. |
| `DATABASE_URL`, `POSTGRES_*`, `PGHOST`, `ConnectionStrings` in `.env.example`, `appsettings*.json` or config | how the SUT finds its database |
| `*.sql` under `migrations/`, `db/`, `schema/` | schema files to load in order |
| `alembic.ini`, `manage.py migrate`, `flyway.conf`, `db/changelog`, `Migrations/` with EF Core, `prisma/schema.prisma`, `knexfile.*` | commands: the SUT's migration tool builds the schema |
| `seed.sql`, `fixtures/`, `db/seeds.rb`, `seed` in `package.json` scripts | commands: the SUT's own seed |
| `*.db`, `*.sqlite`, `sqlite3` in dependencies | SQLite. See Tools, SQLite file copy. |
| `testcontainers` in dependencies | existing: Testcontainers (Component). See the language profile. |
| `pytest-postgresql`, `Respawn`, `DatabaseCleaner`, `database_cleaner` | existing: that reset tool (Component). No preset. |

## Environment

Devbox's PostgreSQL needs no Docker and starts in under a second. Docker
gives the exact image the SUT's compose file names. Pick the one the SUT's
own docs use, since version and extensions must match.

| Package | Add when | Version checked |
|---|---|---|
| `postgresql@<version>` | PostgreSQL without Docker, or for `psql` and `pg_dump` as clients | 18.6. Versions 17 and 18 are listed. |
| `sqlite@<version>` | SQLite SUT, or the `sqlite3` shell | 3.53.3 |

The postgresql plugin sets `PGDATA` and `PGHOST` under
`.devbox/virtenv/postgresql/`, and the server listens on a socket there.
Set `PGPORT` away from a host server and `PGUSER` to match `initdb -U`.

```json
"env": {
  "PGPORT": "5544",
  "PGUSER": "postgres"
}
```

### devbox PostgreSQL

- `echo "PGDATA=$PGDATA PGHOST=$PGHOST PGPORT=$PGPORT"`
  - does: shows where the plugin keeps data and the socket
  - result: exit 0, `PGDATA=<sample>/.devbox/virtenv/postgresql/data PGHOST=<sample>/.devbox/virtenv/postgresql PGPORT=5544`
  - checked: 2026-11-26, sample copy, postgresql 18.6
- `initdb -U postgres --auth=trust`
  - does: makes the data dir, once per working repo
  - result: exit 0, 434 ms
  - checked: 2026-11-26, sample copy, postgresql 18.6
- `devbox services up -b`
  - does: starts the server under process-compose in the background, run at the working repo root
  - result: exit 0, `Process-compose is now running on port 42261`, 224 ms
  - checked: 2026-11-26, sample copy, devbox 0.17.2
- `until pg_isready -q; do sleep 0.1; done; pg_isready`
  - does: waits until the server takes connections
  - result: exit 0, `<sample>/.devbox/virtenv/postgresql:5544 - accepting connections`, 151 ms
  - checked: 2026-11-26, sample copy, postgresql 18.6
- `devbox services stop`
  - does: stops the server, run at the working repo root
  - result: exit 0, `Process-compose stopped successfully.`
  - checked: 2026-11-26, sample copy, devbox 0.17.2

### Docker PostgreSQL

- `docker run -d --rm --name <name> --label framer.root="$ROOT" -p 127.0.0.1:<port>:5432 -e POSTGRES_HOST_AUTH_METHOD=trust postgres:15-alpine && until pg_isready -q -h 127.0.0.1 -p <port>; do sleep 0.1; done`
  - does: starts a throwaway server and waits for it
  - result: exit 0, then `show server_version` printed `15.20`, 975 ms with the image present
  - checked: 2026-11-26, sample, Docker 29.8.1
- `docker rm -f <name>`
  - does: removes it
  - result: exit 0, then `docker ps -aq --filter name=<name> | wc -l` printed `0`
  - checked: 2026-11-26, sample, Docker 29.8.1

## Candidates

| Job | Candidate | Fits when | Cost |
|---|---|---|---|
| E2E | None. | Data setup serves the E2E test, it isn't one. The stack's seed comes from Tools here. | none |
| API | None. | API tests come from `api.md` or the language profile. | none |
| Component | transaction rollback | tests share one connection the harness controls | 47 ms for a delete and rollback of 10,000 rows |
| Component | TRUNCATE and reseed | tests run their own connections, or the app commits | 88 ms for 2 tables and 10,100 rows |
| Component | template database | each test or worker wants its own copy | 87 ms to clone 10,100 rows, 90 ms to drop |
| Component | pg_dump and pg_restore | a snapshot taken once after migrations, restored in place | 98 ms to dump to 45 KB, 79 ms to restore |
| Component | drop and recreate schema | the SUT's migrations or schema file rebuild from nothing | 98 ms with the seed |
| Component | tmpfs container restart | the database runs in Docker and a restart between suites is fine | 925 ms, and all data is gone |
| Component | SQLite file copy | SQLite SUT | 40 ms to copy a 10,100-row file |
| Unit | None. | Unit tests don't touch a database. | none |
| Coverage | None. | Coverage comes from the language profile. | none |
| Property | None. | No property tool here. Generated rows go through the SUT's own API. | none |
| Mutation | None. | Mutation tools belong to the language profile. | none |
| Chaos | `chaos.md` | the database pauses, dies or slows under the SUT | see that profile |

## Tools

### transaction rollback

- jobs: Component
- package: none, SQL `BEGIN` and `ROLLBACK`
- version: PostgreSQL 18.6
- docs: https://docs.sqlalchemy.org/en/20/orm/session_transaction.html#joining-a-session-into-an-external-transaction-such-as-for-test-suites

The harness opens a transaction, hands that connection to the code under
test, and rolls back in teardown. Django's `TestCase` and SQLAlchemy's
`join_transaction_mode="create_savepoint"` work this way. It can't see work
the SUT commits on its own connections, such as from another process.

- `psql -Atd <db> -c "BEGIN; DELETE FROM payments; SELECT count(*) FROM payments; ROLLBACK;" -c "select count(*) from payments"`
  - does: shows a change inside a transaction disappearing at rollback
  - result: exit 0, `BEGIN DELETE 10000 0 ROLLBACK 10000`, 47 ms
  - checked: 2026-11-26, sample copy, postgresql 18.6

### TRUNCATE and reseed

- jobs: Component
- package: none, SQL `TRUNCATE`
- version: PostgreSQL 18.6
- docs: https://www.postgresql.org/docs/current/sql-truncate.html

Name every table with a foreign key between them, or add `CASCADE`. Add
`RESTART IDENTITY` when the seed or the tests assume ids (see Pitfalls).

- `psql -q -v ON_ERROR_STOP=1 -d <db> -c "TRUNCATE payments, people RESTART IDENTITY CASCADE" -f db/seed.sql`
  - does: empties both tables, resets their sequences and reseeds
  - result: exit 0, then `select min(id), count(*) from people` printed `1|100`, 88 ms
  - checked: 2026-11-26, sample copy, postgresql 18.6
- `psql -q -v ON_ERROR_STOP=1 -d <db> -c "TRUNCATE people"`
  - does: shows a truncate that misses a referencing table
  - result: exit 1, `HINT:  Truncate table "payments" at the same time, or use TRUNCATE ... CASCADE.`
  - checked: 2026-11-26, sample copy, postgresql 18.6
- `psql -q -v ON_ERROR_STOP=1 -d <db> -c "TRUNCATE payments, people CASCADE" -f db/seed.sql`
  - does: shows a reseed without `RESTART IDENTITY`
  - result: exit 3, `DETAIL:  Key (person_id)=(2) is not present in table "people".`
  - checked: 2026-11-26, sample copy, postgresql 18.6
- `psql -q -d <db> -c "TRUNCATE payments, people CASCADE" -f db/seed.sql`
  - does: the same without `ON_ERROR_STOP`
  - result: exit 0, with the same `DETAIL` line on stderr
  - checked: 2026-11-26, sample copy, postgresql 18.6

### template database

- jobs: Component
- package: none, `createdb -T` and `dropdb --force` from the postgresql package
- version: PostgreSQL 18.6
- docs: https://www.postgresql.org/docs/current/manage-ag-templatedbs.html

Load the schema and seed into one database once. Then clone it for each
test or each parallel worker, and drop the clone after. The source must have
no other sessions when a clone starts (see Pitfalls).

- `createdb -T <seeded db> <test db>`
  - does: clones the seeded database
  - result: exit 0, then `select count(*) from payments` in the clone printed `10000`, 87 ms
  - checked: 2026-11-26, sample copy, postgresql 18.6
- `dropdb --force <test db>`
  - does: drops the clone, ending any sessions left on it
  - result: exit 0, 90 ms
  - checked: 2026-11-26, sample copy, postgresql 18.6
- `psql -d <seeded db> -c "select pg_sleep(7)" >/dev/null & sleep 0.5; createdb -T <seeded db> <test db>`
  - does: shows a clone while another session holds the source
  - result: exit 1 after 7.1 s, `ERROR:  source database "tally" is being accessed by other users`. With `pg_sleep(2)` it waited and succeeded in 2.1 s.
  - checked: 2026-11-26, sample copy, postgresql 18.6

### pg_dump and pg_restore

- jobs: Component
- package: `pg_dump` and `pg_restore` from the postgresql package
- version: PostgreSQL 18.6
- docs: https://www.postgresql.org/docs/current/app-pgrestore.html

- `pg_dump -Fc -d <db> -f <file>.dump`
  - does: snapshots schema and data in the custom format
  - result: exit 0, a 45,540-byte file, 98 ms
  - checked: 2026-11-26, sample copy, postgresql 18.6
- `pg_restore --clean --if-exists -d <db> <file>.dump`
  - does: drops the dumped objects and restores them in place
  - result: exit 0, then `select count(*) from payments` printed `10000`, 79 ms
  - checked: 2026-11-26, sample copy, postgresql 18.6

### drop and recreate schema

- jobs: Component
- package: none, SQL `DROP SCHEMA`
- version: PostgreSQL 18.6
- docs: https://www.postgresql.org/docs/current/sql-dropschema.html

- `psql -q -v ON_ERROR_STOP=1 -d <db> -c "DROP SCHEMA public CASCADE; CREATE SCHEMA public" -f db/schema.sql -f db/seed.sql`
  - does: rebuilds from nothing with the schema file and the seed
  - result: exit 0, `NOTICE:  drop cascades to 2 other objects`, then `10000` payments, 98 ms
  - checked: 2026-11-26, sample copy, postgresql 18.6

### tmpfs container restart

- jobs: Component
- package: Docker, with `--tmpfs` on the image's data dir
- version: Docker 29.8.1, `postgres:15-alpine`
- docs: https://hub.docker.com/_/postgres

With the data dir on tmpfs, `docker restart` brings the server back empty,
and the image's init runs again. A plain volume keeps the data across a
restart.

- `docker run -d --rm --name <name> --label framer.root="$ROOT" -p 127.0.0.1:<port>:5432 --tmpfs /var/lib/postgresql/data -e POSTGRES_HOST_AUTH_METHOD=trust postgres:15-alpine`
  - does: starts a server whose data lives in memory, then the sample loaded the seed
  - result: exit 0, `10000` payments, 1.1 s including the seed
  - checked: 2026-11-26, sample, Docker 29.8.1
- `docker restart <name> && until pg_isready -q -h 127.0.0.1 -p <port>; do sleep 0.1; done`
  - does: resets it
  - result: exit 0, then the count query failed with `ERROR:  relation "payments" does not exist`, 925 ms
  - checked: 2026-11-26, sample, Docker 29.8.1

### SQLite file copy

- jobs: Component
- package: `sqlite`
- version: 3.53.3
- docs: https://sqlite.org/cli.html

Build a seeded file once, then copy it over the test file before each test.
Nothing else may have the file open while it's copied.

- `sqlite3 seeded.db < db/sqlite.sql`
  - does: builds the seeded file
  - result: exit 0, then `select count(*), sum(cents) from payments` printed `10000|50005000`, 47 ms
  - checked: 2026-11-26, sample copy, sqlite 3.53.3
- `cp seeded.db test.db`
  - does: resets the test file
  - result: exit 0, `10000` payments in the copy, 40 ms including the count
  - checked: 2026-11-26, sample copy, sqlite 3.53.3

## Pitfalls

**A reseed after TRUNCATE breaks when the seed assumes ids.** Without
`RESTART IDENTITY`, the new people got ids from 101 up, and the seed's
payments, which point at ids 1 to 100, failed the foreign key with exit 3.
Tests that assert an id fail the same way. Checked 2026-11-26.

**TRUNCATE refuses a table that another table references.** `TRUNCATE
people` exited 1 because `payments` points at it. Name both tables or add
`CASCADE`. `CASCADE` empties every referencing table, including ones the
test meant to keep. Checked 2026-11-26.

**A template clone waits for other sessions, then fails.** With a 2 s
session open on the source, `createdb -T` waited and succeeded. With a 7 s
session it failed after about 5 s of waiting. The SUT or a pool holding a
connection to the seeded database blocks cloning. Seed through a database
the SUT never connects to. Checked 2026-11-26.

**A rollback can't undo what the SUT commits elsewhere.** The pattern needs
the test and the code under test on one connection. An app started as its
own process, or one that opens its own pool, commits for real. [claude]
unverified here, the sample has no app.

**`pg_isready` passing isn't the same as the seed being loaded.** It says
the server takes connections. The image's own init scripts and the SUT's
migrations may still be running. Wait on a query against a seeded table.
[claude] unverified.

**`psql` keeps going after an error unless told to stop.** The broken
reseed exited 0 without `-v ON_ERROR_STOP=1` and 3 with it. Every load and
reset here passes the flag. Checked 2026-11-26.

**The devbox server and a host server collide on 5432.** Set `PGPORT` in
`devbox.json` as in Environment. The data dir and socket live under
`.devbox/`, which devbox's own `.gitignore` covers. Checked 2026-11-26.

**Seed files and dumps land in `sut/`.** `seeded.db`, `test.db` and
`tally.dump` were written beside the SUT's files. Write them outside `sut/`
or add them to the working repo's `.gitignore`. Checked 2026-11-26.

## Pre-warm

Run `check.sh` before the day. It fills the Nix store with PostgreSQL and
SQLite. Pull the image the SUT's compose file names, since a pull on the
clock costs minutes. The sample's image was already present.

- `profiles/samples/data/check.sh`
  - does: re-runs every record in this profile, from the testFramer root. Needs Docker.
  - result: exit 0, `== 0 unexpected`, 15 s
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox install`
  - does: fills the Nix store with the sample's packages, run at the sample root
  - result: exit 0, `Finished installing packages.`, 687 ms warm
  - checked: 2026-11-26, sample copy, devbox 0.17.2
- `docker image inspect postgres:15-alpine --format "{{.Size}}"`
  - does: checks an image is present without pulling it
  - result: exit 0, `416564364`
  - checked: 2026-11-26, sample, Docker 29.8.1

## Sources

- PostgreSQL TRUNCATE: https://www.postgresql.org/docs/current/sql-truncate.html (read 2026-11-26)
- PostgreSQL template databases: https://www.postgresql.org/docs/current/manage-ag-templatedbs.html (read 2026-11-26)
- PostgreSQL CREATE DATABASE: https://www.postgresql.org/docs/current/sql-createdatabase.html (read 2026-11-26)
- PostgreSQL DROP DATABASE: https://www.postgresql.org/docs/current/sql-dropdatabase.html (read 2026-11-26)
- PostgreSQL DROP SCHEMA: https://www.postgresql.org/docs/current/sql-dropschema.html (link checked 2026-11-26)
- PostgreSQL pg_restore: https://www.postgresql.org/docs/current/app-pgrestore.html (read 2026-11-26)
- SQLAlchemy, joining a session into an external transaction: https://docs.sqlalchemy.org/en/20/orm/session_transaction.html#joining-a-session-into-an-external-transaction-such-as-for-test-suites (read 2026-11-26)
- Django testing tools, TestCase: https://docs.djangoproject.com/en/stable/topics/testing/tools/ (read 2026-11-26)
- devbox postgresql plugin: https://raw.githubusercontent.com/jetify-com/devbox/main/plugins/postgresql.json (read 2026-11-26)
- devbox postgresql process-compose file: https://raw.githubusercontent.com/jetify-com/devbox/main/plugins/postgresql/process-compose.yaml (read 2026-11-26)
- postgres image: https://hub.docker.com/_/postgres (link checked 2026-11-26)
- SQLite CLI: https://sqlite.org/cli.html (link checked 2026-11-26)
