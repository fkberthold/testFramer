#!/usr/bin/env bats
# Docs from data (testFramer-y7n, frank 2026-12-07). Scripts write the
# facts, the docs agent writes prose records that cite them, and PRESENT.md
# is only rendered. The viewer cold read found every stale or false part of
# run 12's docs was agent-typed text. Its worst: "115 more lines run with
# it, mostly the CLI argument checks", while gain.md gave __main__.py +0.

bats_require_minimum_version 1.5.0

setup() {
  S="$BATS_TEST_DIRNAME/../skills/framer-run"
  R="$BATS_TEST_TMPDIR/run"
  mkdir -p "$R/.framer/templates" "$R/harness/e2e" "$R/harness/results"
  cp "$BATS_TEST_DIRNAME/fixtures/docs-data/gain-run12.md" "$R/.framer/gain.md"
  cp "$BATS_TEST_DIRNAME/../templates/framer/templates/"*.md "$R/.framer/templates/"
  printf 'SUT_URL=https://example.com/acme/widget.git\n' > "$R/.framer/sut.env"
  printf 'def test_bound():\n    kept = run()\n    assert kept == ["at"]\n' > "$R/harness/e2e/test_bound.py"
  cat > "$R/harness/results/summary.json" <<'EOF'
{"result": "pass", "layers": [{"layer": "e2e", "result": "pass", "tests": 1, "failures": 0, "errors": 0, "skipped": 0, "seconds": 1}]}
EOF
  printf 'file\ttest\tdriver\tproves\toracle\tkind\tlines\tbranches\tonly\treruns_passed\treruns_run\tkills\tkills_run\tunique_kills\tonly_branches\tverdict\tflag\nharness/e2e/test_bound.py\ttest_bound\tdoc-11\tthe bound is kept\tdoc-11\tspec\t10\t2\t1\t3\t3\t4\t9\t4\t1\tkeep\t\n' > "$R/harness/trace.tsv"
  git -C "$R" init -q
  python3 "$S/facts.py" "$R" >/dev/null
}

P() { python3 "$S/prose.py" "$@"; }

flip() {
  python3 - "$R/.framer/docs/facts.json" "$@" <<'EOF'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
for kv in sys.argv[2:]:
    k, v = kv.split("=")
    d[k]["value"] = int(v)
json.dump(d, open(p, "w"))
EOF
}

@test "facts: gain.md's values are keyed with their source line, and a missing input is null with a why" {
  run python3 "$S/facts.py" "$R" --print
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '."gain.lines.delta".value == 115 and ."gain.lines.delta".source == "gain.md"'
  echo "$output" | jq -e '."gain.module.__main__.gain".value == 0'
  echo "$output" | jq -e '."gain.module.__main__.gain".at == "gain.md:17"'
  echo "$output" | jq -e '."gain.module.__main__".alias | index("CLI")'
  echo "$output" | jq -e '."gain.module.android_handler.gain".value == 87'
  echo "$output" | jq -e '."test.test_bound.kills".value == 4'
  echo "$output" | jq -e '."run.sut_name".value == "widget"'
  rm "$R/.framer/gain.md"
  run python3 "$S/facts.py" "$R" --print
  echo "$output" | jq -e '."gain.lines.delta".value == null and (."gain.lines.delta".why | test("gain.md"))'
}

@test "prose: run 12's false line is refused, for its typed numbers and for naming the CLI with no fact" {
  run P write "$R" PRESENT --id why --slot "What the harness added/why" \
    --text "The old suite covered 746 lines. The harness alone covers 350, and 115 more lines run with it, mostly the CLI argument checks."
  [ "$status" -eq 1 ]
  [[ $output == *"the number '746' is typed"* ]]
  [[ $output == *"the number '115' is typed"* ]]
  [[ $output == *"'CLI' names sut/Whatsapp_Chat_Exporter/__main__.py"* ]]
  [ ! -f "$R/.framer/docs/prose/PRESENT.json" ]
}

@test "prose: citing the CLI's fact, the claim that the gain is the CLI's is false and refused" {
  run P write "$R" PRESENT --id why --slot "What the harness added/why" \
    --text "The harness adds {gain.lines.delta} lines, mostly the CLI argument checks." \
    --claim "largest gain.module.__main__.gain among gain.module.android_handler.gain,gain.module.data_model.gain"
  [ "$status" -eq 1 ]
  [[ $output == *"false now"*"gain.module.__main__.gain is 0"* ]]
}

@test "prose: counts typed as words are refused too" {
  run P write "$R" PRESENT --id one --slot "/one-line" --text "The harness records two SUT bugs."
  [ "$status" -eq 1 ]
  [[ $output == *"the count 'two' is typed as a word"* ]]
}

@test "prose: the honest record is written with the values it read, then goes stale when a fact changes" {
  run P write "$R" PRESENT --id why --slot "What the harness added/why" \
    --text "The harness adds {gain.lines.delta} lines. Most of it is {gain.module.android_handler.label}, +{gain.module.android_handler.gain}." \
    --claim "most gain.module.android_handler.gain of gain.lines.delta" --rests gain.module.__main__.gain
  [ "$status" -eq 0 ]
  [[ $output == *'The harness adds 115 lines. Most of it is `android_handler.py`, +87.'* ]]
  jq -e '.records[0].rests_on."gain.module.__main__.gain" == 0 and .records[0].rests_on."gain.lines.delta" == 115' \
    "$R/.framer/docs/prose/PRESENT.json"
  run P check "$R" PRESENT
  [ "$status" -eq 0 ]
  # Subprocess coverage credits the CLI (testFramer-7qn): the record is
  # stale, and its claim still holds.
  flip gain.module.__main__.gain=41 gain.lines.delta=156
  run P check "$R" PRESENT
  [ "$status" -eq 1 ]
  [[ $output == *"Stale: gain.lines.delta was 115, now 156, gain.module.__main__.gain was 0, now 41"* ]]
  [[ $output != *"False:"* ]]
  # Had the CLI gained more than the Android handler, the claim fails too.
  flip gain.module.__main__.gain=90 gain.lines.delta=193
  run P check "$R" PRESENT
  [[ $output == *"False: most gain.module.android_handler.gain of gain.lines.delta"* ]]
}

@test "prose: a record that cites code lines goes stale when those lines change" {
  run P write "$R" PRESENT --id q1 --slot "Likely questions/questions" --text "Yes, the bound is kept." \
    --field question="Is the bound kept?" --field short="Yes" --field code=harness/e2e/test_bound.py#L3
  [ "$status" -eq 0 ]
  run P check "$R" PRESENT
  [ "$status" -eq 0 ]
  sed -i 's/\["at"\]/["at", "after"]/' "$R/harness/e2e/test_bound.py"
  run P check "$R" PRESENT
  [ "$status" -eq 1 ]
  [[ $output == *"Stale: code:harness/e2e/test_bound.py#L3 was"* ]]
}

@test "render: PRESENT is written whole from facts and records, a hand edit is gone, and a stale record shows its marker" {
  P write "$R" PRESENT --id why --slot "What the harness added/why" \
    --text "Most of it is {gain.module.android_handler.label}." \
    --claim "most gain.module.android_handler.gain of gain.lines.delta" >/dev/null
  P write "$R" PRESENT --id k1 --slot "Tests, key lines/keylines" --text "The bound is kept." \
    --field test=test_bound --field name="Bound" --field code=harness/e2e/test_bound.py#L3 >/dev/null
  python3 -c "
import sys; sys.path.insert(0, '$S'); import docs_layout; docs_layout.write('$R', 'PRESENT')"
  F="$R/.framer/PRESENT.md"
  grep -qF '| **Found** | Lines | 746 of 2419, 30.8% | 350 of 2419, 14.5% | 861 of 2419, 35.6% | +115 |' "$F"
  grep -qF '**Why it matters:** Most of it is [`android_handler.py`](viewer/index.html#explore/file/android_handler.py).' "$F"
  grep -qF '**Bound, doc-11.** Why it exists: doc-11. The bound is kept.' "$F"
  grep -qF 'assert kept == ["at"]' "$F"
  grep -qF '_Not written yet. The docs agent writes this at the end of the run._' "$F"
  echo "a hand edit" >> "$F"
  flip gain.module.android_handler.gain=50
  python3 -c "
import sys; sys.path.insert(0, '$S'); import docs_layout; docs_layout.write('$R', 'PRESENT')"
  ! grep -qF 'a hand edit' "$F"
  grep -qF '_(Stale: gain.module.android_handler.gain was 87, now 50. False: most gain.module.android_handler.gain of gain.lines.delta' "$F"
  grep -qP '^PRESENT\twhy\tWhat the harness added/why\tStale' "$R/.framer/docs/stale.tsv"
  # Each render rewrites the file, one header and one row per stale record.
  [ "$(grep -cP '^doc\t' "$R/.framer/docs/stale.tsv")" -eq 1 ]
  [ "$(grep -cP '^PRESENT\twhy\t' "$R/.framer/docs/stale.tsv")" -eq 1 ]
}

@test "check: docs-check fails on an empty slot, a data slot with no claim, and a stale record" {
  python3 -c "
import sys; sys.path.insert(0, '$S'); import docs_layout; docs_layout.write('$R', 'PRESENT')"
  run python3 "$S/docs-check.py" "$R/.framer" PRESENT
  [ "$status" -eq 1 ]
  [[ $output == *"slot 'Talking points/points': 0 records, 1 at least"* ]]
  P write "$R" PRESENT --id why --slot "What the harness added/why" --text "The harness adds {gain.lines.delta} lines." >/dev/null
  run python3 "$S/docs-check.py" "$R/.framer" PRESENT
  [[ $output == *"slot 'What the harness added/why': this slot is about data, so its record needs a --claim"* ]]
  flip gain.lines.delta=200
  run python3 "$S/docs-check.py" "$R/.framer" PRESENT
  [[ $output == *"docs/prose/PRESENT.json: why: Stale: gain.lines.delta was 115, now 200"* ]]
}

@test "todo: lists each empty slot with what to write, then each stale record" {
  P write "$R" PRESENT --id start --slot "Start it/lead" --text "Nothing needs to be up first." >/dev/null
  run P todo "$R" PRESENT
  [ "$status" -eq 1 ]
  [[ $output == *"PRESENT slot 'Harness layers/lead': no record. Write one: one sentence: how tests reach the SUT"* ]]
  [[ $output != *"Start it/lead"* ]]
}

@test "close: an empty slot says the budget cut it, or in a replay that the replay doesn't write it" {
  mkdir -p "$R/.framer/docs"
  echo budget > "$R/.framer/docs/closed"
  python3 -c "
import sys; sys.path.insert(0, '$S'); import docs_layout; docs_layout.write('$R', 'PRESENT')"
  grep -qF 'Not written: the docs agent ran out of its time budget [claude].' "$R/.framer/PRESENT.md"
  ! grep -qF '_Not written yet. The docs agent writes this at the end of the run._' "$R/.framer/PRESENT.md"
  echo replay > "$R/.framer/docs/closed"
  python3 -c "
import sys; sys.path.insert(0, '$S'); import docs_layout; docs_layout.write('$R', 'PRESENT')"
  grep -qF 'Not written in this replay.' "$R/.framer/PRESENT.md"
}

@test "prose: a comparison or whole-set word needs a claim (run 12's agent wrote 'the most of any test' with none)" {
  run P write "$R" PRESENT --id p1 --slot "Talking points/points" --text "The bound test kills the most of any test."
  [ "$status" -eq 1 ]
  [[ $output == *"'most' compares or covers a whole set"* ]]
  run P write "$R" PRESENT --id p1 --slot "Talking points/points" --text "The bound test kills {test.test_bound.kills}." \
    --claim "nonzero test.test_bound.kills"
  [ "$status" -eq 0 ]
}

@test "facts: a bead merged on main counts as merged even when bd never closed it" {
  printf 'gain\n' > "$R/a.txt"
  git -C "$R" add a.txt && git -C "$R" -c user.name=t -c user.email=t@t commit -qm base
  git -C "$R" branch -M main
  git -C "$R" checkout -qb bead/framer-unit-a
  printf 'x\n' >> "$R/a.txt" && git -C "$R" -c user.name=t -c user.email=t@t commit -qam work
  git -C "$R" checkout -q main
  git -C "$R" -c user.name=t -c user.email=t@t merge -q --no-ff -m "Merge framer-unit-a: Unit a" bead/framer-unit-a
  run python3 -c "
import sys; sys.path.insert(0, '$S'); import facts; print(sorted(facts.git_merges('$R')))"
  [ "$output" = "['framer-unit-a']" ]
}

@test "render: the module table names the gain outside the risk modules, so it adds up to the total" {
  python3 -c "
import sys; sys.path.insert(0, '$S'); import docs_layout; docs_layout.write('$R', 'PRESENT')"
  # Run 12: 87 + 0 + 16 + 0 of 115 in the four risk modules.
  grep -qF '| **Found** | other files |' "$R/.framer/PRESENT.md"
  grep -qF -- '- **other files:** +12 of the +115 lines gained sit outside the risk modules above.' "$R/.framer/PRESENT.md"
}

@test "facts: gain.md's lower bounds, when a test has no cover report, read as at least (testFramer-7qn)" {
  sed -i 's/^| Harness alone | 350 of 2419 | 14.5% |/| Harness alone | at least 350 of 2419 | at least 14.5% |/; s/^| After: both | 861 of 2419 | 35.6% |/| After: both | at least 861 of 2419 | at least 35.6% |/' "$R/.framer/gain.md"
  mkdir -p "$R/.framer/gain" && echo "harness/e2e/test_bound.py::test_bound" > "$R/.framer/gain/harness.missing"
  python3 "$S/facts.py" "$R" >/dev/null
  jq -e '."gain.lines.after".value == 861 and ."gain.lines.lower_bound".value == true' "$R/.framer/docs/facts.json"
  python3 -c "
import sys; sys.path.insert(0, '$S'); import docs_layout; docs_layout.write('$R', 'PRESENT')"
  grep -qF 'The harness adds at least 115 lines' "$R/.framer/PRESENT.md"
  grep -qF '| at least 861 of 2419, 35.6% |' "$R/.framer/PRESENT.md"
  grep -qF '1 harness test has no coverage report: `harness/e2e/test_bound.py::test_bound`.' "$R/.framer/PRESENT.md"
}

# --- BUILD from facts (testFramer-y7n.4) ---

# A run's .framer at merge time: the plan, two gate merges, their briefs, a
# capability summary, the reserve and one shared setup.
build_fixture() {
  local F="$R/.framer"
  printf 'BUILD_START=1000\nCHECK_STOP=75\n' > "$F/run.env"
  cat > "$F/plan.json" <<'JSON'
{"nodes": [
  {"key": "run", "id": "framer-run", "title": "Run", "type": "epic"},
  {"key": "cap", "id": "framer-cap-db", "title": "Capability: db builder", "labels": ["capability"],
   "description": "Builds a db.\n\nFiles: harness/support/db/"},
  {"key": "a", "id": "framer-e2e-bound", "title": "E2E: the bound is kept", "labels": ["test", "layer:e2e"],
   "description": "Checks the date bound.\n\nOracle: doc-11\nFiles: harness/e2e/test_bound.py"},
  {"key": "b", "id": "framer-e2e-later", "title": "E2E: later", "labels": ["test", "layer:e2e"],
   "description": "Waits on the bound.\n\nOracle: doc-12"},
  {"key": "s", "id": "framer-component-ios", "title": "Component: iOS", "labels": ["test", "layer:component"],
   "status": "deferred", "description": "Skipped. iOS parsing. The cut leaves iOS out."}],
 "edges": [
  {"from_key": "a", "to_key": "cap", "type": "blocks"},
  {"from_key": "b", "to_key": "a", "type": "blocks"},
  {"from_key": "a", "to_key": "run", "type": "parent-child"}]}
JSON
  cat > "$F/gate-log.md" <<'LOG'
# Gate log

## T+7 auto framer-cap-db

Merge: `aaa1111`, Capability: db builder
read_depth: auto
Kind: capability

## T+12 live framer-e2e-bound

Merge: `bbb2222`, E2E: the bound is kept
read_depth: brief-lines

- check-brief ok: brief matches the red run, lines: 40, budget 120
LOG
  mkdir -p "$F/briefs" "$F/explain" "$R/harness/support/db"
  printf 'Proves: a message at the bound is kept, per doc-11\nOracle: doc-11\nBreak: sut/a.py:3 change >= to >\nFails: test_bound\nMessage: assert [] == ["at"]\nGuesses:\n- none\n' > "$F/briefs/framer-e2e-bound.md"
  printf 'db gives each test a fresh database. It builds it from a spec.\n' > "$F/explain/framer-cap-db.md"
  printf '# Estimates are the planner'"'"'s guess.\nrank\tid\tstate\testimate\ttitle\treason\n1\tframer-e2e-r1\treserve\t9\tE2E: r1\tat T+60 it needed 17 min\n' > "$F/reserve.tsv"
  printf 'pulled in E2E: r0 at T+30, estimate 9 min, 1 left\n' > "$F/reserve.log"
  printf '"""Build a fresh database from a spec."""\n\n\ndef build_db(spec):\n    return spec\n' > "$R/harness/support/db/__init__.py"
  printf '#!/usr/bin/env bash\n# e2e layer\n# Tool: pytest, from the shared venv\nexec pytest\n' > "$R/harness/e2e/run"
}

render() { python3 -c "import sys; sys.path.insert(0, '$S'); import docs_layout; docs_layout.write('$R', '$1')"; }

@test "facts: BUILD's inputs are keyed with their sources, and a missing one is null with a why" {
  run python3 "$S/facts.py" "$R" --print
  echo "$output" | jq -e '."plan.nodes".value == null and (."plan.nodes".why | test("plan.json"))'
  echo "$output" | jq -e '."merges.rows".value == null and (."merges.rows".why | test("gate-log.md"))'
  build_fixture
  run python3 "$S/facts.py" "$R" --print
  echo "$output" | jq -e '."plan.planned".value == 3 and ."plan.skipped".value == 1 and ."plan.capabilities".value == 1'
  echo "$output" | jq -e '."plan.edges".value | index({"from": "framer-cap-db", "to": "framer-e2e-bound"})'
  echo "$output" | jq -e '."merges.count".value == 2 and ."merges.count".source == "gate-log.md"'
  echo "$output" | jq -e '."merge.framer-e2e-bound.minute".value == 12 and ."merge.framer-e2e-bound.sha".value == "bbb2222"'
  echo "$output" | jq -e '."merge.framer-e2e-bound.tests_added".value == null and (."merge.framer-e2e-bound.tests_added".why | test("git"))'
  echo "$output" | jq -e '."brief.framer-e2e-bound.break".value == "sut/a.py:3 change >= to >" and ."brief.framer-e2e-bound.break".at == "briefs/framer-e2e-bound.md:3"'
  echo "$output" | jq -e '."brief.framer-e2e-bound.message".value == "assert [] == [\"at\"]"'
  echo "$output" | jq -e '."explain.framer-cap-db.first".value == "db gives each test a fresh database."'
  echo "$output" | jq -e '."support.rows".value[0] | .bead == "framer-cap-db" and .provides == ["build_db"] and .at == "harness/support/db/__init__.py#L4"'
  echo "$output" | jq -e '."support.rows".value[0].doc == "Build a fresh database from a spec."'
  echo "$output" | jq -e '."reserve.log".value == ["pulled in E2E: r0 at T+30, estimate 9 min, 1 left"]'
  echo "$output" | jq -e '."harness.layer.e2e.tool".value == "pytest"'
}

@test "render: BUILD's glance counts the merges at each render, never a typed 0 (run 12 said 0 of 10)" {
  build_fixture
  python3 "$S/facts.py" "$R" >/dev/null
  render BUILD
  B="$R/.framer/BUILD.md"
  grep -qF '| **Done** | Merges | 2 merged: capability 1, test 1 |' "$B"
  grep -qF '| **Planned** | Beads planned | 3 planned: capability 1, test 2' "$B"
  grep -qF '| **Skipped** | Skipped beads | 1 skipped: component 1 |' "$B"
  # A merge lands. The glance row moves with it, with no one typing it.
  printf '\n## T+20 auto framer-e2e-later\n\nMerge: `ccc3333`, E2E: later\nread_depth: auto\n' >> "$R/.framer/gate-log.md"
  python3 "$S/facts.py" "$R" >/dev/null
  render BUILD
  grep -qF '| **Done** | Merges | 3 merged: capability 1, test 2 |' "$B"
  grep -qF 'Minutes count from the start of the build. The first merge landed at minute 7 and the last at minute 20. New work stopped at minute 75. 3 merged.' "$B"
  ! grep -qF '0 merged so far' "$B"
}

@test "render: BUILD's tables come from the plan, briefs, gate log, setups and reserve" {
  build_fixture
  python3 "$S/facts.py" "$R" >/dev/null
  render BUILD
  B="$R/.framer/BUILD.md"
  # Beads: Proves and Checks from the brief, else the plan. A gate-log merge has no diff to count.
  grep -qF '| **Done** | E2E: the bound is kept (framer-e2e-bound) | a message at the bound is kept, per doc-11 | doc-11 | not measured |' "$B"
  grep -qF -- '- **E2E: the bound is kept (framer-e2e-bound):** Merged at minute 12 of the build as `bbb2222`. Its test was seen failing on a change planted on purpose: sut/a.py:3 change >= to >.' "$B"
  # With no bd, a bead's state is unknown, never guessed.
  grep -qF '| **Unknown** | E2E: later (framer-e2e-later) | Waits on the bound. | doc-12 | 0 |' "$B"
  grep -qF -- '- **E2E: later (framer-e2e-later):** The task tracker gave no state for it. Waits on E2E: the bound is kept (framer-e2e-bound).' "$B"
  # Bead graph: an arrow from each bead to the bead that waits on it, with its status.
  grep -qF '  n_framer_cap_db --> n_framer_e2e_bound' "$B"
  grep -qF '  n_framer_component_ios["framer-component-ios"]:::skipped' "$B"
  # Read queue: the capability first, with its explain summary.
  grep -qF '| **Unread** | Capability: db builder (framer-cap-db) | 7 | db gives each test a fresh database. |' "$B"
  # Seen failing: the brief's Break and red message.
  grep -qF '| **Red** | E2E: the bound is kept (framer-e2e-bound) | sut/a.py:3 change >= to > | `assert [] == ["at"]` |' "$B"
  # Shared setups: its bead, what it provides and its first docstring line.
  grep -qF '| **Done** | Capability: db builder (framer-cap-db) | `build_db` | [__init__.py:4](../harness/support/db/__init__.py#L4) |' "$B"
  grep -qF -- '- **Capability: db builder (framer-cap-db):** Build a fresh database from a spec.' "$B"
  # Harness layers: the tool its run script names.
  grep -qF '| **Done** | e2e | pytest | 1 test: bound 1 | doc-11 |' "$B"
  # Gaps: the skipped bead with the plan's reason.
  grep -qF -- '- **Component: iOS (framer-component-ios):** iOS parsing. The cut leaves iOS out.' "$B"
  # Reserve: the estimate rule, BUILD's state word, the reason and every pull line.
  grep -qF "Estimates are the planner's guess. 1 reserve bead: in reserve 1." "$B"
  grep -qF '| **Reserve** | E2E: r1 (framer-e2e-r1) | 1 | 9 min | in reserve: at T+60 it needed 17 min | [queue](reserve.tsv) |' "$B"
  grep -qx 'pulled in E2E: r0 at T+30, estimate 9 min, 1 left' "$B"
  # Tests, key lines: a record during the build cites its bead's brief, since trace.tsv comes at wrap.
  P write "$R" BUILD --id k1 --slot "Tests, key lines/keylines" --text "The bound is kept." \
    --field name="Bound" --field bead=framer-e2e-bound --field code=harness/e2e/test_bound.py#L3 >/dev/null
  grep -qF '**Bound, doc-11.** The bound is kept. [test_bound.py:3](../harness/e2e/test_bound.py#L3)' "$B"
  grep -qF 'assert kept == ["at"]' "$B"
  # Before wrap, coverage and its three subsections say measured at wrap.
  rm "$R/.framer/gain.md"
  python3 "$S/facts.py" "$R" >/dev/null
  render BUILD
  [ "$(grep -c '^Measured at the end of the run\.$' "$B")" -eq 4 ]
  grep -qF '| **Pending** | Line coverage | measured at the end |' "$B"
}

@test "render: BUILD with gain.md has its per-module, branch and mutation tables, and passes docs-check's structure" {
  build_fixture
  mkdir -p "$R/sut/Whatsapp_Chat_Exporter"
  for m in android_handler __main__ data_model ios_handler; do echo 'x = 1' > "$R/sut/Whatsapp_Chat_Exporter/$m.py"; done
  python3 "$S/facts.py" "$R" >/dev/null
  render BUILD
  B="$R/.framer/BUILD.md"
  grep -qF '| **Done** | Harness alone | 350 of 2419 | 14.5% | [gain.md](gain.md) |' "$B"
  grep -qF '| **Found** | [`android_handler.py`](viewer/index.html#explore/file/android_handler.py) | 47 of 501, 9.4% | 134, 26.7% | 134, 26.7% | +87 |' "$B"
  grep -qF 'Branches: 14.6% before, 18.1% after, +3.5 points.' "$B"
  grep -qF '| **Done** | Harness alone | 42 of 916 | 4.6% | [gain.md](gain.md) |' "$B"
  grep -qF "After score not measured: the final mutant run is pending. Before, recon's run killed 934 of 6817, 13.7%." "$B"
  run python3 "$S/docs-check.py" "$R/.framer" BUILD
  echo "$output"
  [ -z "$(grep -v '^docs/prose/BUILD.json: slot ' <<<"$output")" ]
}

@test "render: a git merge on main is the merge, with its test count from the diff" {
  build_fixture
  g() { git -C "$R" -c user.name=t -c user.email=t@t "$@"; }
  g checkout -qb main
  echo base > "$R/a.txt"
  g add a.txt
  g commit -qm base
  g checkout -qb bead/framer-e2e-bound
  printf 'def test_one():\n    assert 1\n\ndef test_two():\n    assert 2\n' > "$R/harness/e2e/test_two.py"
  g add harness/e2e/test_two.py
  g commit -qm work
  g checkout -q main
  g merge -q --no-ff -m "Merge framer-e2e-bound: E2E: the bound is kept" bead/framer-e2e-bound
  python3 "$S/facts.py" "$R" >/dev/null
  render BUILD
  B="$R/.framer/BUILD.md"
  # git wins over gate-log.md, which also logs the capability's merge.
  grep -qF '| **Done** | Merges | 1 merged: capability 0, test 1 |' "$B"
  grep -qE '^\| \*\*Done\*\* \| E2E: the bound is kept \(framer-e2e-bound\) \| .* \| doc-11 \| 2 \|' "$B"
  grep -qE '^  framer-e2e-bound :[0-9]+, [0-9]+$' "$B"
}

# --- RECON from facts (testFramer-y7n.5) ---

# A run's .framer at recon final: the lanes, report.md, two entries (one a
# conflict), an open intent pick with its brief, a default, and the code.
recon_fixture() {
  local F="$R/.framer"
  mkdir -p "$F/recon" "$F/gain" "$R/sut/pkg"
  printf 'STATUS: final 9/9 lanes 03:16\nHOLES:        store.py 10%%, no test\n' > "$F/report.md"
  printf 'STATUS: done\nUPDATED: 03:12\nLINE: SUT SHAPE: CLI: one console script\n---\nTop of the pyramid: invocations, exit code out.\n' > "$F/recon/shape.md"
  printf 'STATUS: done\nUPDATED: 03:12\nLINE: STAND UP: yes, via `pip install -e .` (9s). CLI only\nENV: ready 03:12\nREADY: none\n---\n' > "$F/recon/standup.md"
  printf 'STATUS: done\nUPDATED: 03:15\nLINE: EXISTING: 1 file, 10 tests\nSLOW: tests/test_big.py::test_big | 90.0s | over the 60 s cap, passed, left out of fast runs\n---\nLayers: unit in test_cli\nRan: 10 (9 passed, 0 failed, 0 errors, 0 skipped)\n' > "$F/recon/tests.md"
  printf 'STATUS: done\nUPDATED: 03:15\nLINE: COVERAGE: 40%% line, risk 10%%: thin\nMATURITY: thin, 10 tests ran, 40.0%% line (40/100), risk modules 10.0%% (5/50), mature at 80/70\n---\nHoles: sut/pkg/store.py 10%%, the store\n' > "$F/recon/coverage.md"
  printf 'STATUS: running\nUPDATED: 03:20\nLINE: MUTATION: pending, 10/90 mutants run, stops 03:40\n---\n' > "$F/recon/mutation.md"
  printf 'STATUS: running\nUPDATED: 03:20\nLINE: SLOW RUN: running\n---\n' > "$F/recon/slow.md"
  printf 'STATUS: done\nUPDATED: 03:12\nLINE: STAKES: none from Frank yet. Then lost records [claude]\nRISK: sut/pkg/store.py\n---\nRanked areas [claude]:\n1. Storage, store.py. Breaks: a saved record is lost. Who notices: the user.\n2. Command line, cli.py. Breaks: a wrong flag exits 0.\n' > "$F/recon/stakes.md"
  printf 'sut/pkg/store.py\t5\t50\t\t0\t0\t\n' > "$F/gain/before.tsv"
  printf '# Stakes\n' > "$F/stakes.md"
  printf 'def main(args):\n    if args.a and args.b:\n        fail("only one mode")\n' > "$R/sut/pkg/cli.py"
  seq 1 9 | sed 's/^/x = /' > "$R/sut/pkg/store.py"
  printf '# pkg\n\nRun it.\nA saved record survives a restart.\n' > "$R/sut/README.md"
  cat > "$F/expectations.md" <<'MD'
# Expectations

### doc-1 (rank 2) [claude]
Claim: cli given -a and -b together exits 2 with "only one mode"
Source: sut/pkg/cli.py:3
Area: sut/pkg/cli.py
Confidence: medium, the message states it
Conflict: sut/pkg/cli.py:2 joins the flags with and [claude]

### doc-2 (rank 2) [claude]
Claim: a saved record survives a restart
Source: sut/README.md:4
Message: sut/pkg/store.py:9 stderr "record saved"
Area: sut/pkg/store.py
Confidence: high, the README and the message agree
MD
  cat > "$F/picks.md" <<'MD'
# Picks

## intent-doc-1
Kind: intent
Q: Should -a with -b fail? Each picks a mode.
Terms: -a and -b pick a mode.
Doc: "only one mode" (sut/pkg/cli.py:3)
Code: `if args.a and args.b:` (sut/pkg/cli.py:2) fires when both are set.
Intent: high. The message states it.
Options: doc, code
If doc: tests assert -a -b exits 2. A user sees an error. Risk: none.
If code: tests assert it runs. A user sees a run. Risk: a bug pinned.
Evidence: ran it (logs/x.log)
Rec: doc [claude]
Why: The message says so. The code agrees.
Unanswered: no test asserts it.
Pick:

## cleanup
Kind: stakes
Q: How do tests clean up?
Options: tmp-per-test
Rec: tmp-per-test [claude]
Why: Files only, no store.
Pick: tmp-per-test [default]
MD
}

recon_render() { python3 "$S/docs-render.py" "$R" recon; }

@test "facts: RECON's inputs are keyed with their sources, and a missing one is null with a why" {
  recon_fixture
  rm "$R/.framer/recon/stakes.md"
  run python3 "$S/facts.py" "$R" --print
  echo "$output" | jq -e '."recon.maturity.class".value == "thin" and ."recon.maturity.line_covered".value == 40'
  echo "$output" | jq -e '."recon.maturity.class".at == "recon/coverage.md:4"'
  echo "$output" | jq -e '."recon.tests.ran".value == 10 and ."recon.tests.slow_rows".value[0].seconds == 90'
  echo "$output" | jq -e '."recon.standup.command".value == "pip install -e ." and ."recon.standup.seconds".value == 9'
  echo "$output" | jq -e '."recon.mutation.status".value == "running" and ."recon.mutation.killed" == null'
  echo "$output" | jq -e '."recon.risk_modules".value == null and (."recon.risk_modules".why | test("stakes.md"))'
  echo "$output" | jq -e '."entries.count".value == 2 and ."entries.conflicts".value == 1 and ."entry.doc-1.confidence".value == "medium"'
  echo "$output" | jq -e '."pick.intent-doc-1.state".value == "open" and ."pick.cleanup.state".value == "default"'
  echo "$output" | jq -e '."picks.open".value == 1 and ."picks.default".value == 1'
  echo "$output" | jq -e '."pick.intent-doc-1.code_matches".value == true'
  rm "$R/.framer/picks.md"
  run python3 "$S/facts.py" "$R" --print
  echo "$output" | jq -e '."picks.count".value == null and (."picks.count".why | test("picks.md"))'
}

@test "facts: a doctest suite's DOCTESTS line is a fact the docs can state (testFramer-qkr)" {
  recon_fixture
  run python3 "$S/facts.py" "$R" --print
  echo "$output" | jq -e '."recon.tests.doctests" == null'
  printf 'DOCTESTS: 72 examples in 6 modules of bond_pricing, no test files, and nothing in the project runs them\n' >> "$R/.framer/recon/tests.md"
  run python3 "$S/facts.py" "$R" --print
  echo "$output" | jq -e '."recon.tests.doctests".value | test("nothing in the project runs them")'
  echo "$output" | jq -e '."recon.tests.doctests".at | test("recon/tests.md:")'
}

@test "render: RECON is rendered whole at recon final, its open pick a Decide row holding the brief" {
  recon_fixture
  recon_render
  D="$R/.framer/RECON.md"
  grep -qF '| **Decide** | Should -a with -b fail? | doc, code | recommended doc, waiting for the user | how clear the intent is: high, a doc and code conflict |' "$D"
  grep -qF -- '- **Should -a with -b fail?:** Pick intent-doc-1. Each picks a mode. The user hasn'"'"'t answered it.' "$D"
  grep -qF '  Doc: "only one mode" (sut/pkg/cli.py:3) Code: `if args.a and args.b:` (sut/pkg/cli.py:2) fires when both are set.' "$D"
  grep -qF -- '- **How do tests clean up?:** Pick cleanup, decided by default. Files only, no store. The user can change it by saying so.' "$D"
  grep -qF '| **Risk** | Coverage | thin: 40.0% of lines (40 of 100), 10.0% in the riskiest files (5 of 50). Mature means at least 80% of lines and 70% in the riskiest files |' "$D"
  grep -qF '| **Pending** | Mutation | pending, 10/90 mutants run, stops 03:40 |' "$D"
  grep -qF '| **Passed** | Its own test suite | 10 tests: 9 passed, 1 left out of the runs: over the slow-test time limit 1, `test_big` 90.0 s, slow run pending |' "$D"
  grep -qF '| **Pending** | Plan | not drafted yet |' "$D"
  grep -qF 'There are 2 behaviors across 2 risk areas: 1 spec, 0 characterization and 1 intent picks.' "$D"
  # A message row links the doc and the code line.
  grep -qF '| high | spec | [README.md:4](../sut/README.md#L4), [store.py:9](../sut/pkg/store.py#L9) |' "$D"
  # The check holds the render to docs.md. Only the prose slot the recon agent owes is left.
  run python3 "$S/docs-check.py" "$R/.framer" RECON
  echo "$output"
  [ "$output" = "docs/prose/RECON.json: slot '/one-line': no record. Write one: one or two sentences: what recon means for the plan, citing the facts it rests on" ]
}

@test "render: RECON's counts follow later stages, never a snapshot (the cold read's 03:16 RECON at T+82)" {
  recon_fixture
  recon_render
  D="$R/.framer/RECON.md"
  grep -qF '| **Decide** | User'"'"'s picks | 2 picks: 0 answered, 1 waiting, 1 decided by default |' "$D"
  grep -qF '| **Found** | Doc and code conflicts | 1 conflict in 2 entries:' "$D"
  # Frank answers. framer.sh pick renders RECON, so the row flips with no one editing it.
  (cd "$R" && bash "$S/framer.sh" pick intent-doc-1 doc)
  grep -qF '| **Picked** | User'"'"'s picks | 2 picks: 1 answered, 0 waiting, 1 decided by default |' "$D"
  grep -qF '| **Picked** | Should -a with -b fail? | doc, code | recommended doc, picked doc, the user'"'"'s answer |' "$D"
  # The plan lands, a bead merges, the docs lane appends an entry, and the slow and mutation runs finish.
  cat > "$R/.framer/plan.json" <<'JSON'
{"nodes": [{"key": "a", "id": "framer-e2e-modes", "title": "E2E: one mode", "labels": ["test", "layer:e2e"],
  "description": "Checks -a with -b.\n\nDriver: pick intent-doc-1\nOracle: doc-1"},
 {"key": "b", "id": "framer-e2e-store", "title": "E2E: store", "labels": ["test", "layer:e2e"],
  "description": "Checks a save.\n\nOracle: doc-2"}], "edges": []}
JSON
  printf '# Gate log\n\n## T+20 live framer-e2e-modes\n\nMerge: `abc1234`, E2E: one mode\n' > "$R/.framer/gate-log.md"
  printf '\n### char-1 (rank 4) [claude]\nClaim: a bad flag exits 2\nSource: sut/pkg/cli.py:1\nArea: sut/pkg/cli.py\nConfidence: none, nothing states it\n' >> "$R/.framer/expectations.md"
  printf 'STATUS: done\nUPDATED: 03:40\nLINE: SLOW RUN: 1 of 1 passed\nRESULT: tests/test_big.py::test_big | passed | 95s | none | logs/slow-run-1.log\n---\n' > "$R/.framer/recon/slow.md"
  printf 'STATUS: done\nUPDATED: 03:40\nLINE: MUTATION: 30/90 killed (33.3%%), meaningful 20/60 (33.3%%), in 2 files, 40 survive\n---\n' > "$R/.framer/recon/mutation.md"
  python3 "$S/docs-render.py" "$R" merged
  grep -qF '| **Pending** | Plan | 2 planned: capability 0, test 2, 1 merged |' "$D"
  grep -qF '| **Done** | E2E: one mode (framer-e2e-modes) | Checks -a with -b. | [plan.json](plan.json) |' "$D"
  grep -qF -- '- **E2E: one mode (framer-e2e-modes):** Merged at minute 20 of the build.' "$D"
  grep -qF 'There are 3 behaviors across 2 risk areas: 1 spec, 1 characterization and 1 intent picks.' "$D"
  grep -qF '| **Unknown** | Command line: char-1 |' "$D"
  grep -qF '`test_big` 90.0 s, slow run passed in 95 s |' "$D"
  grep -qF '| **Found** | Mutation | 30 of 90 scored mutants killed, 33.3%, 20 of 60 meaningful mutants |' "$D"
  grep -qF 'Planned beads on it: 1, done 1.' "$D"
  ! grep -qF 'not drafted yet' "$D"
}

# The history lane's output (testFramer-6w8.11): its ranked fix commits,
# the host's fetch, and three entries: a fix with no test, a fix that came
# with one, and an open bug report.
history_fixture() {
  local F="$R/.framer"
  mkdir -p "$F/recon" "$F/history"
  printf '# rank\tsha\tdate\tkind\tfix_without_test\tweak\tlinked\tfiles\ttests\tfunctions\tsubject\n' > "$F/recon/history.tsv"
  printf '1\tabc1234\t2026-01-08\tfix\t1\t-\t3\tsut/pkg/store.py\t-\tsave\tFix a lost save\n' >> "$F/recon/history.tsv"
  printf '2\tdef5678\t2026-01-11\tfix\t0\t-\t5\tsut/pkg/cli.py\tsut/tests/test_cli.py\tmain\tFix the mode check (#5)\n' >> "$F/recon/history.tsv"
  printf '3\t0123abc\t2026-01-14\tfix\t1\t-\t-\tsut/pkg/cli.py\t-\tmain\tFix the exit code\n' >> "$F/recon/history.tsv"
  printf '{"repo": "o/r", "counts": {"items": 12, "open_bugs": 1}, "items": []}\n' > "$F/history/github.json"
  mkdir -p "$F/logs/history" && printf 'commit def5678\n' > "$F/logs/history/def5678.diff"
  cat >> "$F/expectations.md" <<'MD'

### doc-1001 (rank 2) [claude]
Claim: a save survives a crash mid-write
Source: commit abc1234 "Fix a lost save"
Issue: https://github.com/o/r/issues/3 (read 2026-12-10) "Saves vanish"
Area: sut/pkg/store.py
Confidence: high, issue #3 and the fix agree
Regression: no test came with the fix

### doc-1002 (rank 2) [claude]
Claim: -a with -b exits 2
Source: commit def5678 "Fix the mode check (#5)"
Area: sut/pkg/cli.py
Confidence: medium, the message states it
Regression: the fix changed sut/tests/test_cli.py

### doc-1003 (rank 2) [claude]
Claim: an empty name is refused
Source: https://github.com/o/r/issues/20 (read 2026-12-10)
Area: sut/pkg/store.py
Confidence: medium, the open report states it
Known-bug: open since 2026-01-01, "Empty names get saved"
MD
}

@test "facts: the history lane's fix commits, fetch and entries are counted (testFramer-6w8.12)" {
  recon_fixture
  run python3 "$S/facts.py" "$R" --print
  echo "$output" | jq -e '."history.fixes".value == null and (."history.fixes".why | test("history.tsv"))'
  history_fixture
  run python3 "$S/facts.py" "$R" --print
  echo "$output" | jq -e '."history.fixes".value == 3 and ."history.untested".value == 2 and ."history.linked".value == 2'
  echo "$output" | jq -e '."history.items".value == 12 and ."history.open_bugs".value == 1'
  echo "$output" | jq -e '."history.entries".value == ["doc-1001", "doc-1002", "doc-1003"]'
  echo "$output" | jq -e '."history.regressions".value == 2 and ."history.regressions_untested".value == 1 and ."history.known_bugs".value == 1'
}

@test "render: RECON's From history section counts the fixes and lists each entry (testFramer-6w8.12)" {
  recon_fixture
  recon_render
  D="$R/.framer/RECON.md"
  grep -qF 'Not measured: recon/history.tsv isn'"'"'t written.' "$D"
  history_fixture
  recon_render
  [ "$(grep '^## ' "$D" | grep -A1 -x '## From history' | tail -1)" = "## Draft plan" ]
  grep -qF 'Of 3 fix commits in the history, 2 came with no test and 2 name an issue or pull request. Recon turned 2 into behaviors to test, 1 of them from fixes with no test, and found 1 open bug reports to pin.' "$D"
  grep -qF '| **Risk** | `abc1234` Fix a lost save | a save survives a crash mid-write (doc-1001) | none | [issue #3](https://github.com/o/r/issues/3) |' "$D"
  grep -qF '| **Tested** | `def5678` Fix the mode check (#5) | -a with -b exits 2 (doc-1002) | sut/tests/test_cli.py | [def5678.diff](logs/history/def5678.diff) |' "$D"
  grep -qF '| **Open** | issue #20 | an empty name is refused (doc-1003) | none yet: a test expected to fail pins it | [issue #20](https://github.com/o/r/issues/20) |' "$D"
  grep -qF 'Still open: open since 2026-01-01, "Empty names get saved".' "$D"
  run python3 "$S/docs-check.py" "$R/.framer" RECON
  echo "$output"
  [ "$output" = "docs/prose/RECON.json: slot '/one-line': no record. Write one: one or two sentences: what recon means for the plan, citing the facts it rests on" ]
}

@test "render: PRESENT counts past bug fixes with a test and open reports pinned (testFramer-6w8.12)" {
  recon_fixture
  history_fixture
  printf 'harness/unit/test_store.py\ttest_save_survives\tdoc-1001\ta save survives\tdoc-1001\tspec\t4\t0\t0\t3\t3\t1\t2\t1\t0\tkeep\t\n' >> "$R/harness/trace.tsv"
  printf 'harness/unit/test_store.py\ttest_empty_name\tdoc-1003\tan empty name is refused\tdoc-1003\tspec\t2\t0\t0\t3\t3\t0\t2\t0\t0\texpected failure\t\n' >> "$R/harness/trace.tsv"
  python3 "$S/facts.py" "$R" >/dev/null
  render PRESENT
  F="$R/.framer/PRESENT.md"
  grep -qF '| **Found** | Past bug fixes with a test | 1 of 2 | 1 of 2 | 2 of 2 | +1 |' "$F"
  grep -qF -- '- **Past bug fixes with a test:** Regression tests for 1 past bugs, from the project'"'"'s history. 1 of its 2 fixes came with no test' "$F"
  grep -qF '| **Found** | Open bug reports pinned | 0 of 1 | 1 of 1 | 1 of 1 | +1 |' "$F"
  # Before the history lane ran, neither row shows.
  rm "$R/.framer/recon/history.tsv"
  sed -i '/^### doc-100[123]/,$d' "$R/.framer/expectations.md"
  python3 "$S/facts.py" "$R" >/dev/null
  render PRESENT
  ! grep -qF 'Past bug fixes' "$F"
}

@test "render: a brief whose quoted code changed says it's stale, and a record replaces a row note" {
  recon_fixture
  sed -i 's/args.a and args.b/args.a or args.b/' "$R/sut/pkg/cli.py"
  recon_render
  grep -qF '_(Stale: the code at sut/pkg/cli.py:2 has changed since recon quoted it.' "$R/.framer/RECON.md"
  P write "$R" RECON --id n1 --slot "Stakes and risk areas/note/area 1" --text "The user finds out after the data is gone." >/dev/null
  grep -qF -- '- **risk area 1:** The user finds out after the data is gone.' "$R/.framer/RECON.md"
  run P write "$R" RECON --id one --slot /one-line --text "The store sits at 10% coverage."
  [ "$status" -eq 1 ]
  [[ $output == *"the number '10%' is typed"* ]]
  P write "$R" RECON --id one --slot /one-line --text "The risk modules sit at {recon.maturity.risk_pct} line coverage." >/dev/null
  grep -qF '**Why it matters:** The risk modules sit at 10.0% line coverage.' "$R/.framer/RECON.md"
  run P todo "$R" RECON
  [ "$status" -eq 0 ]
}

@test "record: framer.sh record renders RECON before it commits, and waits for a final report" {
  recon_fixture
  sed -i '1s/final/running/' "$R/.framer/report.md"
  (cd "$R" && bash "$S/framer.sh" record recon)
  [ ! -f "$R/.framer/RECON.md" ]
  run bash -c "cd '$R' && bash '$S/framer.sh' docs-render recon"
  [ "$status" -eq 1 ]
  [[ $output == *"report.md isn't final"* ]]
  sed -i '1s/running/final/' "$R/.framer/report.md"
  (cd "$R" && bash "$S/framer.sh" record recon)
  git -C "$R" show HEAD:.framer/RECON.md | grep -qF '| **Decide** | Should -a with -b fail?'
}

@test "facts: reserve beads count as merged, and a restored checkpoint's merges aren't stamped T+0 (cold read 2026-12-08)" {
  run python3 -c "
import sys, os, json; sys.path.insert(0, '$S'); import facts
F = facts.Facts('$R')
F.put('merges.rows', [{'id': 'framer-r1'}], 'git')
F.put('reserve.rows', [{'rank': 1, 'id': 'framer-r1', 'state': 'reserve', 'estimate': 12, 'title': 'R one', 'reason': 'not reached'},
                       {'rank': 2, 'id': 'framer-r2', 'state': 'reserve', 'estimate': 12, 'title': 'R two', 'reason': 'not reached'}], 'reserve.tsv')
F.put('reserve.log', ['pulled in R two at T+8, estimate 12 min, 1 left'], 'reserve.log')
F.put('beads.merged', 0, 'bd list')
facts.reconcile(F)
rows = F.out['reserve.rows']['value']
print(rows[0]['state'], rows[1]['state'], F.out['beads.merged']['value'])"
  [ "$output" = "merged pulled 1" ]
}

@test "facts: the points of line gain come from gain.md's Gain row, not two rounded percents" {
  sed -i 's/^| Gain | +115 lines | +4.8 points |/| Gain | +115 lines | +4.7 points |/' "$R/.framer/gain.md"
  python3 "$S/facts.py" "$R" >/dev/null
  jq -e '."gain.lines.points".value == 4.7' "$R/.framer/docs/facts.json"
}

@test "render: a reserve bead never pulled reads Reserve, in the Beads table and the graph (cold read 2026-12-08)" {
  run python3 -c "
import sys; sys.path.insert(0, '$S'); import docs_layout as d
b = {'merged': False, 'status': 'open', 'reserve': 'reserve', 'kind': 'test'}
print(d.state_word(b))"
  [ "$output" = "Reserve" ]
  grep -qF '"Reserve": "reserve"' "$S/docs_layout.py"
}

# --- the reviewer pass (testFramer-y7n.8) ---

# A stub reviewer: prints the JSON the model would, from $REVIEW_REPLY.
review_stub() {
  printf '#!/usr/bin/env bash\ncat > /dev/null\ncat "%s"\n' "$BATS_TEST_TMPDIR/reply.json" > "$BATS_TEST_TMPDIR/reviewer"
  chmod +x "$BATS_TEST_TMPDIR/reviewer"
  export FRAMER_REVIEW_CMD="$BATS_TEST_TMPDIR/reviewer"
}

@test "review: words that fix a key at a value the fact doesn't hold dispute the record, until its text changes" {
  P write "$R" PRESENT --id q1 --slot "Likely questions/questions" --text "The harness adds {gain.lines.delta} lines." \
    --field question="How much?" --field short="Some" --field code=harness/e2e/test_bound.py#L3 >/dev/null
  review_stub
  # The reviewer reads the number back to the wrong key: a gain of 115 read as android_handler's gain.
  echo '{"records": [{"id": "q1", "values": [{"key": "gain.module.android_handler.gain", "value": 115, "quote": "adds 115 lines"}], "relations": []}]}' > "$BATS_TEST_TMPDIR/reply.json"
  run P review "$R" PRESENT
  [ "$status" -eq 1 ]
  [[ $output == *"Disputed: the text reads gain.module.android_handler.gain as 115 ('adds 115 lines'), but the fact is 87"* ]]
  run P check "$R" PRESENT
  [ "$status" -eq 1 ]
  [[ $output == *"Disputed:"* ]]
  # A rewrite needs a fresh review, and a right reading clears it.
  P write "$R" PRESENT --id q1 --slot "Likely questions/questions" --text "The harness adds {gain.lines.delta} lines to coverage." \
    --field question="How much?" --field short="Some" --field code=harness/e2e/test_bound.py#L3 >/dev/null
  run P check "$R" PRESENT
  [[ $output == *"not reviewed since its text changed"* ]]
  echo '{"records": [{"id": "q1", "values": [{"key": "gain.lines.delta", "value": 115, "quote": "adds 115 lines"}], "relations": []}]}' > "$BATS_TEST_TMPDIR/reply.json"
  run P review "$R" PRESENT
  [ "$status" -eq 0 ]
  run P check "$R" PRESENT
  [ "$status" -eq 0 ]
}

@test "review: a relation the text implies is checked by arithmetic, and the model never sees a value" {
  P write "$R" PRESENT --id p1 --slot "Talking points/points" --text "The CLI module {gain.module.__main__.label} matters." \
    --field show=harness/e2e/test_bound.py#L3 >/dev/null
  review_stub
  echo '{"records": [{"id": "p1", "values": [], "relations": ["largest gain.module.__main__.gain among gain.module.android_handler.gain"]}]}' > "$BATS_TEST_TMPDIR/reply.json"
  run P review "$R" PRESENT
  [ "$status" -eq 1 ]
  [[ $output == *"the text implies largest gain.module.__main__.gain among gain.module.android_handler.gain, which is false"* ]]
  run python3 -c "
import sys; sys.path.insert(0, '$S'); import review, prose, facts
F = facts.load('$R'); rec = prose.load('$R', 'PRESENT')[0]
p = review.prompt_for('$R', F, [rec])
print('87' in p.split('Records:')[1].split('Candidate keys:')[1])"
  [ "$output" = "False" ]
}

@test "facts: a live rework counts from the bead's notes, so BUILD says 1 reworked (testFramer-own.250)" {
  # Run demo-qs-1 reworked greeks-constant live. gate-log.md logs only a
  # rework after merge, so facts said 0 and BUILD said 0 reworked.
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/bd" <<'EOF'
#!/usr/bin/env bash
cat <<'JSON'
[{"id": "framer-unit-greeks-constant", "title": "Unit: greeks constant", "status": "closed", "labels": ["test"],
  "notes": "[claude] evidence\nResult: 12 passed\n[frank] rework: pin the stake 2 rule, not the noise.\n[claude] evidence (rework)\nResult: 1 xfailed"},
 {"id": "framer-unit-sharpe-def", "title": "Unit: sharpe def", "status": "closed", "labels": ["test"],
  "notes": "[claude] evidence\nResult: 3 passed\nReworked nothing: [frank] rework is only a line start."}]
JSON
EOF
  chmod +x "$BATS_TEST_TMPDIR/bin/bd"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH" python3 "$S/facts.py" "$R" >/dev/null
  jq -e '."gate.reworks".value == 1 and ."gate.reworks".source == "bd list"' "$R/.framer/docs/facts.json"
  jq -e '."gate.reworked".value == ["framer-unit-greeks-constant"]' "$R/.framer/docs/facts.json"
  python3 -c "
import sys; sys.path.insert(0, '$S'); import docs_layout; docs_layout.write('$R', 'BUILD')"
  grep -qF '2 merged, 1 sent back for rework' "$R/.framer/BUILD.md"
  # With no bd, a rework after merge still counts from gate-log.md.
  printf '# Gate log\n\n## T+30 rework framer-unit-a\n\nFix bead: framer-unit-a-fix\n' > "$R/.framer/gate-log.md"
  printf '#!/usr/bin/env bash\nexit 1\n' > "$BATS_TEST_TMPDIR/bin/bd"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH" python3 "$S/facts.py" "$R" >/dev/null
  jq -e '."gate.reworks".value == 1 and ."gate.reworks".source == "gate-log.md"' "$R/.framer/docs/facts.json"
}

@test "render: a table row's bare stake names link into Explore, links and code spans kept (testFramer-own.252)" {
  # Run demo-qs-1's rows quoted briefs and pick answers that named stakes
  # in plain words, so docs-check failed 6 rows that prose couldn't fix.
  run python3 -c "
import sys; sys.path.insert(0, '$S'); import docs_layout as d
class C:
    def v(self, k, default=None):
        return 3 if k == 'stakes.count' else default
row = '| **Done** | Reserve (x) | pinned as a strict xfail, stake 2 real bug, for stake 1 and stake 9. | [stake 3](viewer/index.html#explore/stake/stake-3) \`stake 1\` mistake 1 |'
print(d.link_stakes(C(), row))"
  [ "$status" -eq 0 ]
  [ "$output" = '| **Done** | Reserve (x) | pinned as a strict xfail, [stake 2](viewer/index.html#explore/stake/stake-2) real bug, for [stake 1](viewer/index.html#explore/stake/stake-1) and stake 9. | [stake 3](viewer/index.html#explore/stake/stake-3) `stake 1` mistake 1 |' ]
}

# testFramer-1mq.11 and .12 [frank 2026-12-08]: no point where a reader new
# to the project feels lost. Frank couldn't read "The stakes lane says: ...
# Hotspot rank 1: 43 fix commits, churn 117. ... No plan bead names its files"
# before any plan existed.
@test "plain words: a risk area reads as a sentence, the plan line says not drafted, then flags a planning gap (testFramer-1mq.11)" {
  recon_fixture
  printf '# rank\tpath\tfixes\tuntested\tchurn\trecent\tlast\n1\tsut/pkg/store.py\t7\t3\t20\t1\t2026-01-01\n2\tsut/pkg/cli.py\t4\t1\t9\t1\t2026-01-01\n' > "$R/.framer/recon/hotspots.tsv"
  recon_render
  D="$R/.framer/RECON.md"
  grep -qF -- '- **risk area 1:** Top risk area: storage, in [`store.py`](viewer/index.html#explore/file/store.py), the most bug-fixed file (7 bug fixes in 20 changes). What goes wrong: a saved record is lost. Who would notice: the user. The plan isn'"'"'t drafted yet, so no test is planned for it yet.' "$D"
  grep -qF '| **Risk** | Top risk area | Storage, in [`store.py`]' "$D"
  grep -qF '| **Pending** | Plan | not drafted yet |' "$D"
  ! grep -qF 'The stakes lane says' "$D"
  ! grep -qiE 'churn|No plan bead names' <(sed '/^## Terms/,$d' "$D")
  # A plan whose only bead is on cli.py leaves storage, the top area, a planning gap, said in the glance too.
  cat > "$R/.framer/plan.json" <<'JSON'
{"nodes": [{"key": "a", "id": "framer-e2e-flags", "title": "E2E: flags", "labels": ["test", "layer:e2e"],
  "description": "Checks a flag.\n\nDriver: sut/pkg/cli.py\nOracle: doc-1"}], "edges": []}
JSON
  python3 "$S/docs-render.py" "$R" merged
  grep -qF 'the user. **Planning gap:** no planned bead touches this area'"'"'s files or the rules recon found in them.' "$D"
  grep -qF '**Planning gap:** no planned bead touches it.' "$D"
  grep -qF '**Planning gap:** no planned bead touches risk area 1.' "$D"
  grep -qF 'Who would notice' "$D"
  grep -qF -- '- **risk area 2:** Second risk area: command line, in [`cli.py`](viewer/index.html#explore/file/cli.py), the second most bug-fixed file (4 bug fixes in 9 changes). What goes wrong: a wrong flag exits 0. Planned beads on it: 1,' "$D"
}

@test "plain words: each page's Terms define every jargon word it uses, and docs-check fails on rig tokens (testFramer-1mq.12)" {
  recon_fixture
  recon_render
  D="$R/.framer/RECON.md"
  # Every term the list maps a word to is in the glossary, so a page can always define it.
  run python3 -c "
import json, sys
sys.path.insert(0, '$S')
import docs_layout as d
define, _ = d.jargon()
missing = sorted(set(define.values()) - set(d.glossary()))
print(' '.join(missing))"
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
  # The rendered page defines what it uses: risk area, stake, pick and the rest.
  grep -qF -- '- **risk area:** ' "$D"
  grep -qF -- '- **pick:** ' "$D"
  run python3 "$S/docs-check.py" "$R/.framer" RECON
  ! [[ $output == *"rig jargon"* ]]
  # A rig token in a record fails the check, whatever the Terms say.
  P write "$R" RECON --id n2 --slot "Stakes and risk areas/note/area 2" --text "It merged auto before CHECK_STOP." >/dev/null
  run python3 "$S/docs-check.py" "$R/.framer" RECON
  [[ $output == *"'CHECK_STOP' is rig jargon. Say it in plain words"* ]]
  [[ $output == *"'merged auto' is rig jargon. Say it in plain words"* ]]
  # A word on the list with no definition on the page fails too.
  run python3 -c "
import sys
sys.path.insert(0, '$S')
import docs_layout as d
page = 'The top hotspot is store.py.\n\n## Terms\n\n- **bead:** a task.\n'
print(d.jargon_problems(page, d.terms_defined(page)))
page += '- **hotspot:** a file fixed often.\n'
print(d.jargon_problems(page, d.terms_defined(page)))"
  [ "$status" -eq 0 ]
  [[ ${lines[0]} == *"(1, \"'hotspot' is rig jargon with no definition on the page."* ]]
  [ "${lines[1]}" = "[]" ]
}

# Run demo-qs-2 (testFramer-1mq.14 follow-up). BUILD said "79 beads in all"
# beside beads.total 82, since 3 survivor beads came after the plan. It linked
# explore/file/__init__.py, a name two SUT files share. It said beads were
# unfinished "when time ran out" when the user had ended the build on budget.
@test "plain words: the plan line adds the beads added during the build, a shared basename links its path, and unfinished means by the stop" {
  mkdir -p "$R/sut/pkg/sub"
  : > "$R/sut/pkg/__init__.py"
  : > "$R/sut/pkg/sub/__init__.py"
  : > "$R/sut/pkg/core.py"
  run python3 -c "
import sys
sys.path.insert(0, '$S')
import docs_layout as d
class C:
    def __init__(self, f): self.f = f
    def v(self, k, default=None): return self.f.get(k, default)
print(d.plan_rest(C({'plan.planned': 76, 'plan.reserve': 0, 'plan.skipped': 3, 'beads.added': 3})))
print(d.plan_rest(C({'plan.planned': 13, 'plan.reserve': 3, 'plan.skipped': 2})))
print(d.stop_words(C({'run.check_stop': 195})))
print(d.stop_words(C({})))
c = d.Ctx('$R', 'BUILD')
print(c.file_id('sut/pkg/__init__.py'), c.file_id('sut/pkg/core.py'))"
  echo "$output"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = ", plus 3 added during the build from the reserve queue, 79 beads to build. 3 more were left out of the plan, 82 beads in all" ]
  [ "${lines[1]}" = ", plus 3 in reserve, 16 beads to build. 2 more were left out of the plan, 18 beads in all" ]
  [ "${lines[2]}" = "the build's stop at minute 195" ]
  [ "${lines[3]}" = "the build's stop" ]
  [ "${lines[4]}" = "sut/pkg/__init__.py core.py" ]
}

# Run demo-qs-2: a pick's options named a survivor bead by its id alone, and a
# skipped bead's plan text said "blast radius". Both are agent text the
# renderer quotes, so it names the bead and swaps the rig word.
@test "plain words: a quoted bare bead id gets its name, and a rig word in plan text gets plain words" {
  run python3 -c "
import sys
sys.path.insert(0, '$S')
import docs_layout as d
d.beads = lambda c: {'framer-unit-surv-a-1': {'id': 'framer-unit-surv-a-1', 'title': 'Untested: a.py, lines 1-9'}}
print(d.with_names(None, 'If current: framer-unit-surv-a-1 becomes Kind spec. Keep Untested: a.py, lines 1-9 (framer-unit-surv-a-1).'))
print(d.clean_text('Recon ranks them lowest by blast radius.'))"
  echo "$output"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "If current: Untested: a.py, lines 1-9 (framer-unit-surv-a-1) becomes Kind spec. Keep Untested: a.py, lines 1-9 (framer-unit-surv-a-1)." ]
  [ "${lines[1]}" = "Recon ranks them lowest by how far a break would spread." ]
}

# Run demo-qs-2's reviewer read "`aggregate_returns`" back to a bug's cause,
# sut/quantstats/utils.py::aggregate_returns, and the backticks disputed it.
@test "review: a word read back in backticks or quotes matches the fact it names" {
  run python3 -c "
import sys; sys.path.insert(0, '$S'); import review
print(review.same('\`aggregate_returns\`', 'sut/quantstats/utils.py::aggregate_returns', None))
print(review.same('\"escaped\"', 'escaped.', None))
print(review.same('\`ghpr\`', 'sut/quantstats/utils.py::aggregate_returns', None))"
  [ "${lines[0]}" = True ]
  [ "${lines[1]}" = True ]
  [ "${lines[2]}" = False ]
}

# Run demo-qs-2's unfinished beads planned strict xfails for bugs no test on
# main confirms. Their notes say so, and a bug-free plan gets no extra words.
@test "plain words: an unmerged bead's plan that names a bug says nothing on main confirms it" {
  run python3 -c "
import sys
sys.path.insert(0, '$S')
import docs_layout as d
print(d.plan_proves('risk_of_ruin gives a float, and two strict xfails pin real bugs.'))
print(d.plan_proves('kurtosis matches the definition'))"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "Its brief, the worker's plan for it, says it proves: risk_of_ruin gives a float, and two strict xfails pin real bugs. It didn't merge, so no test on main confirms the bug its plan names." ]
  [ "${lines[1]}" = "Its brief, the worker's plan for it, says it proves: kurtosis matches the definition." ]
}

@test "facts: a clocked run's clock length, and the end-of-run measure a later full measure replaced" {
  # demo-qs-3 had a 90-minute clock. Its own checked measure at the end got
  # 38.9 s and left most probes unmeasured, and a full measure after the run
  # replaced checked.json. The pages had no fact for either (testFramer-4e9).
  mkdir -p "$R/.framer/checked"
  printf 'BUILD_MINUTES=90\nCHECK_STOP=75\n' > "$R/.framer/run.env"
  printf '{"secs": 38.9, "budget": 30.0, "probes": 1352, "runs": 29, "unfinished": 803}\n' > "$R/.framer/checked/wrap.json"
  run python3 "$S/facts.py" "$R" --print
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '."run.clock_minutes".value == 90 and ."run.clock_minutes".source == "run.env"'
  echo "$output" | jq -e '."checked.wrap.secs".value == 38.9 and ."checked.wrap.secs".source == "checked/wrap.json"'
  echo "$output" | jq -e '."checked.wrap.unfinished".value == 803 and ."checked.wrap.probes".value == 1352'
  printf 'CLOCK=unclocked\nBUILD_MINUTES=600\n' >> "$R/.framer/run.env"
  rm "$R/.framer/checked/wrap.json"
  run python3 "$S/facts.py" "$R" --print
  echo "$output" | jq -e 'has("run.clock_minutes") | not'
  echo "$output" | jq -e 'has("checked.wrap.secs") | not'
}

# testFramer-1mq.5: run bp-pc2's RECON said "1380 of 1937 scored mutants"
# beside its own note that 1930 are scored. Recon scored 1937, and the run
# later left 7 more out as wording-only, so gain.md scored 1930 with the
# same 1380 killed. RECON now gives gain.md's base and says why recon's
# first count differs.
@test "render: RECON's mutation row gives gain.md's scored base, and says what recon's first count held" {
  recon_fixture
  printf 'STATUS: done\nUPDATED: 03:40\nLINE: MUTATION: 30/90 killed (33.3%%), meaningful 20/60 (33.3%%), in 2 files, 40 survive\n---\n' > "$R/.framer/recon/mutation.md"
  recon_render
  D="$R/.framer/RECON.md"
  # gain.md has no score yet, so recon's own count shows.
  grep -qF '| **Found** | Mutation | 30 of 90 scored mutants killed, 33.3%, 20 of 60 meaningful mutants |' "$D"
  ! grep -qF "Recon's first count" "$D"
  cat >> "$R/.framer/gain.md" <<'MD'

## Mutation on the risk modules

Recon made 95 mutants. All of them ran. Of the 95 run, 7 are left out as equivalent or wording-only, so 88 are scored.

Over all 88 scored mutants: before 30 killed, 34.1%. After 50 killed, 56.8%.

| Module | Run in both | Killed before | Killed after | Newly killed |
|---|---|---|---|---|
| Meaningful only | 58 | 20, 34.5% | 30, 51.7% | +10 |
MD
  recon_render
  grep -qF '| **Found** | Mutation | 30 of 88 scored mutants killed, 34.1%, 20 of 58 meaningful mutants |' "$D"
  grep -qF 'and its tests killed 30 of 88 mutants, copies of the code' "$D"
  grep -qF "Recon's first count, in recon/mutation.md at 03:40, was 30/90 killed. The 2 mutants it held beyond the final count had no test kill them, and every page leaves them out." "$D"
  ! grep -qE '\b90 scored|of 90 mutants' "$D"
  # docs-check still finds recon's own result on the page.
  run python3 "$S/docs-check.py" "$R/.framer" RECON
  [[ $output != *"mutation result"* ]]
  # The count check finds one scored base on the page.
  run python3 -c 'import sys, json; sys.path.insert(0, sys.argv[1]); import canon
print("\n".join(m for _, _, m in canon.check({"RECON": open(sys.argv[2]).read()}, json.load(open(sys.argv[3]))) if "scored" in m))' \
    "$S" "$D" "$R/.framer/docs/facts.json"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

# testFramer-1mq.5: run bp-pc2's RECON linked its top hotspot, setup.py, into
# Explore. setup.py has no mutants and no coverage, so Explore has no page
# for it, and the export check failed the link while docs-check passed it
# (testFramer-own.272).
@test "render: a file Explore's tree doesn't hold isn't linked, and docs-check agrees" {
  recon_fixture
  printf 'from setuptools import setup\nsetup()\n' > "$R/sut/setup.py"
  printf '# rank\tpath\tfixes\tuntested\tchurn\trecent\tlast\n1\tsut/setup.py\t3\t0\t9\t1\t2026-01-01\n2\tsut/pkg/store.py\t2\t3\t20\t1\t2026-01-01\n' > "$R/.framer/recon/hotspots.tsv"
  recon_render
  D="$R/.framer/RECON.md"
  # No tree yet, so every file links, as before.
  grep -qF '| **Found** | Hotspots | [`setup.py`](viewer/index.html#explore/file/setup.py) 3 fixes, [`store.py`](viewer/index.html#explore/file/store.py) 2 fixes |' "$D"
  mkdir -p "$R/.framer/viewer/explore"
  echo '{"project":{"groups":[{"id":"pkg","files":[{"path":"sut/pkg/store.py","key":"store.py"},{"path":"sut/pkg/cli.py","key":"cli.py"}]}]}}' \
    > "$R/.framer/viewer/explore/tree.json"
  recon_render
  grep -qF '| **Found** | Hotspots | `setup.py` 3 fixes, [`store.py`](viewer/index.html#explore/file/store.py) 2 fixes |' "$D"
  run python3 "$S/docs-check.py" "$R/.framer" RECON
  echo "$output"
  [[ $output != *'setup.py'* ]]
}

# testFramer-1mq.5: run bp-pc2's BUILD said a bead "found 2 real bugs". It
# counted the bead's tests, and read as the run's bug count, which was 8.
@test "render: a bead's bug note names the functions its tests pin, never a count of tests as bugs" {
  run python3 - "$S" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import docs_layout
class C:
    f = {"bug.t_a.cause": "sut/p/v.py::annuity_rate", "bug.t_b.cause": "sut/p/v.py::annuity_periods",
         "bug.t_c.cause": "sut/p/v.py::annuity_periods"}
    def v(self, k, d=None):
        return self.f.get(k, d)
c = C()
print(docs_layout.bug_found_words(c, ["t_a"]))
print(docs_layout.bug_found_words(c, ["t_a", "t_b"]))
print(docs_layout.bug_found_words(c, ["t_b", "t_c"]))
print(docs_layout.bug_found_words(c, ["t_a", "t_x"]))
PY
  echo "$output"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = 'It found a real bug, pinned by `t_a` as an expected failure.' ]
  [ "${lines[1]}" = 'It found real bugs in `annuity_rate` and `annuity_periods`, pinned by `t_a`, `t_b` as expected failures.' ]
  [ "${lines[2]}" = 'It found a real bug in `annuity_periods`, pinned by `t_b`, `t_c` as expected failures.' ]
  [ "${lines[3]}" = 'It found real bugs, pinned by `t_a`, `t_x` as expected failures.' ]
  ! grep -qE '[0-9]+ real bugs' <<< "$output"
}

# testFramer-1mq.5: run bp-pc2's PRESENT pasted gain.md's Test, Left out by
# and Reason table, whose columns aren't the template's, with the test unlinked.
@test "render: PRESENT gives the tests the mutation runs left out as a sentence, each linked" {
  run python3 - "$S" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import docs_layout
lines = ["The mutation runs left out 1 harness test after it broke a run's clean baseline, so the after score ran without it and reads low.",
         "| Test | Left out by | Reason |", "|---|---|---|",
         "| `harness/e2e/test_rt.py::test_npv_at_irr_is_zero` | the job at merge 21 | ass... |"]
print("\n".join(docs_layout.left_out_words(None, lines)))
PY
  echo "$output"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  [ "$output" = "The mutation runs left out 1 harness test after it broke a run's clean baseline, so the after score ran without it and reads low. Left out: [\`test_npv_at_irr_is_zero\`](viewer/index.html#explore/test/harness/e2e/test_rt.py::test_npv_at_irr_is_zero), by the job at merge 21, failing with \`ass...\`." ]
}

# testFramer-6w8.24: in smoke run cc-smoke-1 the per-merge mutation preflight
# failed at T+41, and every page said a bare "not measured". The measure
# watch names each fault in logs/watch/faults.tsv. A fault still open is the
# why of each measure it broke, and every page that says not measured says it.
@test "facts: an open measure fault is the why of each measure it broke, on PRESENT and the report, and a repaired one adds nothing" {
  sed -i -e 's/^| Harness alone | 350 of 2419 | 14.5% |$/| Harness alone | not measured | not measured |/' \
    -e 's/ After: pending\..*$/ After: not run./' "$R/.framer/gain.md"
  mkdir -p "$R/.framer/logs/watch"
  W="$R/.framer/logs/watch/faults.tsv"
  {
    printf '# time\tfault\tkind\tdetail\tstate\n'
    printf "1700000000\tmutation:preflight\tpreflight\tThe per-merge mutation preflight failed, so the watch reinstalled the harness's JS packages into the mutation copy and reran mutinc.sh's preflight, and it still fails: Cannot find package 'fast-check'\tblocked\n"
    printf '1700000001\tcoverage:job:trace-wrap\tdead-job\tThe background job trace-wrap stopped with no result, so the watch started job trace-wrap again, and it stopped again with no result.\tblocked\n'
    printf '1700000002\tmutation:stale\treport-stale\tThe per-merge mutation run has not processed 2 merges: framer-x merged 12 min ago\trepaired\n'
    printf '1700000003\tcoverage:drop\tcoverage-drop\tCoverage after is below before: old news\tcleared\n'
  } > "$W"
  mu="the per-merge mutation preflight failed, so the watch reinstalled the harness's JS packages into the mutation copy and reran mutinc.sh's preflight, and it still fails: Cannot find package 'fast-check'"
  tw="the background job trace-wrap stopped with no result, so the watch started job trace-wrap again, and it stopped again with no result"
  python3 "$S/facts.py" "$R" >/dev/null
  J="$R/.framer/docs/facts.json"
  jq -e --arg w "$mu" '."gain.mutants.state".value == "not measured" and ."gain.mutants.state".why == $w' "$J"
  jq -e --arg w "$mu" '."gain.mutants.after.lo".value == null and ."gain.mutants.after.lo".why == $w and ."gain.mutants.after.lo".fault == ["mutation:preflight"]' "$J"
  jq -e --arg w "$tw" '."gain.lines.alone".value == null and ."gain.lines.alone".why == $w and ."gain.lines.alone_pct".why == $w' "$J"
  jq -e --arg w "$tw" '."checked.state".value == "not measured" and ."checked.state".why == $w and ."checked.after_pct".why == $w' "$J"
  # A measure a fault didn't keep from its value keeps it with no why, and a
  # repaired or cleared fault says nothing.
  jq -e '."gain.lines.after".value == 861 and (."gain.lines.after" | has("why") | not)' "$J"
  ! grep -qE 'processed 2 merges|old news' "$J"
  python3 -c "
import sys; sys.path.insert(0, '$S'); import docs_layout; docs_layout.write('$R', 'PRESENT')"
  F="$R/.framer/PRESENT.md"
  grep -qF "| **Found** | Lines | 746 of 2419, 30.8% | not measured: $tw | 861 of 2419, 35.6% | +115 |" "$F"
  grep -qF "| **Pending** | Mutants killed | see gain.md | see gain.md | not measured: $mu | none |" "$F"
  grep -qF "| **Pending** | Mutants killed | final run not measured: $mu |" "$F"
  python3 "$S/report.py" render "$R" "$R/report.html"
  # The page wraps each jargon word in an abbr with its meaning.
  H=$(python3 -c 'import html, re, sys; print(html.unescape(re.sub(r"</?abbr[^>]*>", "", open(sys.argv[1]).read())))' "$R/report.html")
  [[ $H == *"<td>Mutants killed, whole project</td><td>not measured</td><td>not measured: $mu</td>"* ]]
  [[ $H == *"<td>Decision outcomes checked on purpose</td><td>not measured</td><td>not measured: $tw</td>"* ]]
  [[ $H == *"Not measured: $tw."* ]]
  [[ $H == *'<div class="k">Mutants killed</div><div class="v">not measured</div><div class="s">The per-merge mutation preflight failed'* ]]
  # Once the watch repairs them, the pages say not measured as before.
  sed -i 's/\tblocked$/\trepaired/' "$W"
  python3 "$S/facts.py" "$R" >/dev/null
  jq -e 'has("gain.lines.alone") | not' "$J"
  jq -e '."gain.mutants.state" | has("why") | not' "$J"
  jq -e '."checked.state".why == "checked.py run hasn'"'"'t written checked/checked.json"' "$J"
  python3 -c "
import sys; sys.path.insert(0, '$S'); import docs_layout; docs_layout.write('$R', 'PRESENT')"
  grep -qF '| **Found** | Lines | 746 of 2419, 30.8% | not measured | 861 of 2419, 35.6% | +115 |' "$F"
  ! grep -qE 'trace-wrap|preflight' "$F"
}
