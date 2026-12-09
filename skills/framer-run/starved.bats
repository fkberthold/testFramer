#!/usr/bin/env bats
# starved.py finds code a fixture gap starves: a loop whose header ran and
# body never did, a nothing-guard that returned before the rest ran, and an
# if on a row field whose body never ran (testFramer-28x).

setup() {
  S="$BATS_TEST_DIRNAME/starved.py"
  R="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$R/sut/app" "$R/harness/support/fakedb" "$R/harness/e2e" "$R/.framer/logs/trace/covers"
  cat > "$R/sut/app/store.py" <<'EOF'
def read_media(db, out):
    cur = db.execute("SELECT path FROM media JOIN chat ON media.chat = chat.id")
    for row in cur:
        out.append(row["path"])
        out.append(fmt(row))
    return out


def fmt(row):
    name = row["path"]
    size = row["size"]
    return f"{name} {size}"


def read_calls(db, out):
    total = db.execute("SELECT count(*) FROM calls").fetchone()[0]
    if total == 0:
        return
    for row in db.execute("SELECT * FROM calls"):
        out.append(row)
    out.append("calls done")


def handle(msg, out):
    if msg["status"] == 6:
        out.append("system")
        out.append(msg["data"])
        out.append(msg["who"])
    out.append(msg["text"])


def filtered(rows, flt):
    if not flt:
        return rows
    keep = [r for r in rows if r in flt]
    keep.sort()
    keep.reverse()
    return keep


def read_text(db, out):
    for row in db.execute("SELECT text FROM messages"):
        out.append(row["text"])
    return out


def never(x):
    y = x + 1
    z = y * 2
    return z
EOF
  printf 'from fakedb import build\n\ndef test_export():\n    pass\n' > "$R/harness/e2e/test_export.py"
  : > "$R/harness/support/fakedb/__init__.py"
  RAN='1, 2, 3, 6, 9, 15, 16, 17, 18, 24, 25, 29, 32, 33, 34, 41, 42, 43, 44, 47'
  MISSING='4, 5, 10, 11, 12, 19, 20, 21, 26, 27, 28, 35, 36, 37, 38, 48, 49, 50'
  printf '{"files": {"app/store.py": {"executed_lines": [%s], "missing_lines": [%s]}}}\n' "$RAN" "$MISSING" \
    > "$R/.framer/logs/trace/covers/1.json"
  echo 'harness/e2e/test_export.py::test_export' > "$R/.framer/logs/trace/covers/1.id"
}

@test "each starved block is listed, biggest first, with what it reaches and where its rows come from" {
  run python3 "$S" scan "$R"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "# 3 starved blocks behind 11 statements in 1 file, from 1 report (all)" ]
  [[ ${lines[1]} == "# rank"* ]]
  [ "${lines[2]}" = "$(printf '1\tsut/app/store.py\t4\t5\tloop\tread_media\t5\t2\tfmt\trows of media, chat\tharness/support/fakedb\t1')" ]
  [ "${lines[3]}" = "$(printf '2\tsut/app/store.py\t19\t21\tempty\tread_calls\t3\t3\t-\trows of calls\tharness/support/fakedb\t1')" ]
  [ "${lines[4]}" = "$(printf '3\tsut/app/store.py\t26\t28\trows\thandle\t3\t3\t-\tmsg['"'"'status'"'"'] == 6\tharness/support/fakedb\t1')" ]
  [ "${#lines[@]}" -eq 5 ]
}

@test "an argument guard, a loop that ran and a function no test ran are not starved" {
  run python3 "$S" scan "$R"
  [[ $output != *filtered* ]]
  [[ $output != *read_text* ]]
  [[ $output != *never* ]]
}

@test "--min leaves out smaller blocks" {
  run python3 "$S" scan "$R" --min 4
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 3 ]
  [[ ${lines[2]} == *read_media* ]]
}

@test "lcov reports give the same blocks" {
  rm "$R/.framer/logs/trace/covers/1.json"
  {
    echo "SF:$R/sut/app/store.py"
    for n in 1 2 3 6 9 15 16 17 18 24 25 29 32 33 34 41 42 43 44 47; do echo "DA:$n,1"; done
    for n in 4 5 10 11 12 19 20 21 26 27 28 35 36 37 38 48 49 50; do echo "DA:$n,0"; done
    echo end_of_record
  } > "$R/.framer/logs/trace/covers/1.info"
  run python3 "$S" scan "$R"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "# 3 starved blocks behind 11 statements in 1 file, from 1 report (all)" ]
}

@test "--from recon reads only recon's reports and says when there are none" {
  run python3 "$S" scan "$R" --from recon
  [ "$status" -eq 0 ]
  [ "$output" = "# no coverage reports (recon)" ]
  mkdir -p "$R/.framer/logs/coverage"
  cp "$R/.framer/logs/trace/covers/1.json" "$R/.framer/logs/coverage/coverage.json"
  run python3 "$S" scan "$R" --from recon
  [ "${lines[0]}" = "# 3 starved blocks behind 11 statements in 1 file, from 1 report (recon)" ]
  # A recon report names no test, so no fixture either.
  [[ ${lines[2]} == *"$(printf '\t-\t0')" ]]
}

@test "a line any report ran counts as run" {
  printf '{"files": {"app/store.py": {"executed_lines": [4, 5], "missing_lines": []}}}\n' > "$R/.framer/logs/trace/covers/2.json"
  run python3 "$S" scan "$R"
  [ "${lines[0]}" = "# 2 starved blocks behind 6 statements in 1 file, from 2 reports (all)" ]
  [[ $output != *read_media* ]]
}

@test "a bad argument prints usage" {
  run python3 "$S" scan
  [ "$status" -eq 2 ]
  [[ $output == usage:* ]]
  run python3 "$S" scan "$R" --from nowhere
  [ "$status" -eq 2 ]
}

@test "shapes lists the data each RISK file reads, from the code alone" {
  mkdir -p "$R/.framer/recon"
  printf 'STATUS: done\nRISK: sut/app/\n---\n' > "$R/.framer/recon/stakes.md"
  run python3 "$S" shapes "$R"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "# 3 data shapes in 1 file, no recon coverage report" ]
  [ "${lines[2]}" = "$(printf 'sut/app/store.py\t4\t5\tloop\tread_media\t5\trows of media, chat\t-')" ]
  [ "${lines[3]}" = "$(printf 'sut/app/store.py\t19\t21\tempty\tread_calls\t3\trows of calls\t-')" ]
  [ "${lines[4]}" = "$(printf 'sut/app/store.py\t26\t28\trows\thandle\t3\tmsg['"'"'status'"'"'] == 6\t-')" ]
  # read_text's loop has 1 statement, under STARVED_MIN.
  STARVED_MIN=1 run python3 "$S" shapes "$R"
  [[ $output == *"$(printf 'read_text\t1\trows of messages')"* ]]
}

@test "shapes marks what recon's coverage ran, and takes files by name" {
  mkdir -p "$R/.framer/logs/coverage"
  printf '{"files": {"app/store.py": {"executed_lines": [1, 2, 3, 4, 5], "missing_lines": []}}}\n' > "$R/.framer/logs/coverage/coverage.json"
  run python3 "$S" shapes "$R" sut/app/store.py
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "# 3 data shapes in 1 file, 2 not run by the SUT's own suite" ]
  [[ ${lines[2]} == *"$(printf 'read_media\t5\trows of media, chat\tyes')" ]]
  [[ ${lines[3]} == *"$(printf '\tno')" ]]
}
