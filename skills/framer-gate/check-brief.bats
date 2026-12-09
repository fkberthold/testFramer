#!/usr/bin/env bats
# Tests for check-brief.sh, which holds a worker's brief against its red-run
# log and its branch before the gate shows Frank the brief instead of the diff.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  CHECK="$BATS_TEST_DIRNAME/check-brief.sh"
  R="$BATS_TEST_TMPDIR/root"
  ID=framer-api-orders
  BR="bead/$ID"
  git init -q -b main "$R"
  mkdir -p "$R/harness" "$R/sut" "$R/.framer/templates/harness" "$R/.framer/briefs" "$R/.framer/logs"
  echo "#!/bin/sh" > "$R/harness/run"
  echo 30 > "$R/sut/total"
  printf 'one\ntwo\n' > "$R/.framer/templates/harness/README.md"
  git -C "$R" add -A && git -C "$R" commit -qm base
  git -C "$R" checkout -q -b "$BR"
  mkdir -p "$R/harness/api"
  for i in $(seq 1 20); do echo "line $i"; done > "$R/harness/api/test_orders.py"
  git -C "$R" add -A && git -C "$R" commit -qm "$ID: orders"
  git -C "$R" checkout -q main
  BRIEF="$R/.framer/briefs/$ID.md"
  RED="$R/.framer/logs/$ID-red.log"
  cat > "$BRIEF" <<'MD'
# Brief: framer-api-orders
Proves: an order for 2 widgets totals $30.00, the top stake.
Oracle: dict-1: the page shows a total of $30.00
Break: sut/total:1 set to 0
Fails: test_total_dict_1
Message: expected 30, got 0
Pattern: none
Key lines:
- harness/api/test_orders.py:12 asserts the total
- harness/api/test_orders.py:14-16 checks the line items
Guesses:
- none
MD
  cat > "$RED" <<'LOG'
Bead: framer-api-orders
Command: FRAMER_BEAD=framer-api-orders harness/run api
Exit: 1
--- break
diff --git a/sut/total b/sut/total
--- a/sut/total
+++ b/sut/total
@@ -1 +1 @@
-30
+0
--- output
FAILED harness/api/test_orders.py::test_total_dict_1 - expected 30, got 0
1 failed
LOG
}

chk() { run bash "$CHECK" --brief "$BRIEF" --red "$RED" --repo "$R" --branch "$BR" --oracle "dict-1, doc-2" "$@"; }

@test "a brief that matches its red run passes and prints its key lines" {
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"ok: brief matches the red run"* ]]
  [[ $output == *"harness/api/test_orders.py:12: line 12"* ]]
  [[ $output == *"harness/api/test_orders.py:16: line 16"* ]]
  [[ $output != *"harness/api/test_orders.py:13:"* ]]
}

@test "a failing test the red run doesn't name is a mismatch" {
  sed -i 's/^Fails: .*/Fails: test_refund_doc_2/' "$BRIEF"
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"mismatch: the brief says test_refund_doc_2 fails, the red run's output doesn't name it"* ]]
}

@test "a failure message the red run didn't print is a mismatch" {
  sed -i 's/^Message: .*/Message: expected 30, got 31/' "$BRIEF"
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"mismatch: the brief's message \"expected 30, got 31\" isn't in the red run's output"* ]]
}

@test "a red log that passed is a mismatch" {
  sed -i 's/^Exit: 1/Exit: 0/' "$RED"
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"mismatch: the red run passed (Exit: 0)"* ]]
}

@test "a break in a file the red run didn't change is a mismatch" {
  sed -i 's|^Break: .*|Break: sut/orders.py:88 set total to 0|' "$BRIEF"
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"mismatch: the brief says the break was in sut/orders.py, the red run changed sut/total"* ]]
}

@test "a missing red log is a mismatch" {
  rm "$RED"
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"mismatch: no red log at $RED"* ]]
}

@test "a missing brief fails" {
  rm "$BRIEF"
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"brief: missing $BRIEF"* ]]
}

@test "a brief without a field fails, naming it" {
  sed -i '/^Guesses:/d' "$BRIEF"
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"brief: no Guesses line"* ]]
}

@test "an oracle entry the bead doesn't cite fails" {
  sed -i 's/^Oracle: .*/Oracle: doc-9: something else/' "$BRIEF"
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"brief: Oracle cites doc-9, which the bead's Oracle line doesn't"* ]]
}

@test "a docstring the bead's Oracle cites counts as the brief's oracle (testFramer-own.124)" {
  sed -i 's|^Oracle: .*|Oracle: docstring sut/total:1: the total in cents|' "$BRIEF"
  run bash "$CHECK" --brief "$BRIEF" --red "$RED" --repo "$R" --branch "$BR" --oracle "doc-2, docstring sut/total:1"
  [ "$status" -eq 0 ]
  run bash "$CHECK" --brief "$BRIEF" --red "$RED" --repo "$R" --branch "$BR" --oracle "doc-2"
  [ "$status" -eq 1 ]
  [[ $output == *"brief: Oracle cites docstring sut/total:1, which the bead's Oracle line doesn't"* ]]
}

@test "a cited definition counts as the brief's oracle, beside or without an entry (testFramer-6ew.6)" {
  sed -i 's|^Oracle: .*|Oracle: definition sample skewness (Fisher-Pearson adjusted G1), independent calc|' "$BRIEF"
  chk
  [ "$status" -eq 0 ]
  sed -i 's|^Oracle: .*|Oracle: dict-1, definition sample skewness, independent calc|' "$BRIEF"
  chk
  [ "$status" -eq 0 ]
}

@test "a capability brief may say Oracle: none" {
  sed -i 's/^Oracle: .*/Oracle: none, capability/' "$BRIEF"
  run bash "$CHECK" --brief "$BRIEF" --red "$RED" --repo "$R" --branch "$BR" --kind capability
  [ "$status" -eq 0 ]
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"brief: Oracle cites no entry"* ]]
}

@test "a key line in a file the bead didn't change fails" {
  sed -i 's|^- harness/api/test_orders.py:12 .*|- sut/total:1 the value|' "$BRIEF"
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"brief: key line sut/total:1 is in a file this bead didn't change"* ]]
}

@test "a key line past the end of its file fails" {
  sed -i 's|test_orders.py:12 |test_orders.py:40 |' "$BRIEF"
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"brief: key line harness/api/test_orders.py:40 is past the end of the file (20 lines)"* ]]
}

@test "more than 10 key lines fails" {
  sed -i 's|test_orders.py:14-16 |test_orders.py:3-13 |' "$BRIEF"
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"brief: 12 key lines, limit 10"* ]]
}

@test "no key lines fails" {
  sed -i '/^- harness/d' "$BRIEF"
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"brief: no key lines"* ]]
}

@test "a brief longer than one screen fails" {
  for i in $(seq 1 30); do echo "- guess $i"; done >> "$BRIEF"
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"brief: 42 lines, limit 30"* ]]
}

@test "the line count is printed, and a diff more than twice its budget is flagged" {
  chk --budget 50
  [ "$status" -eq 0 ]
  [[ $output == *"lines: 20, budget 50"* ]]
  [[ $output != *"far over budget"* ]]
  chk --budget 9
  [ "$status" -eq 0 ]
  [[ $output == *"far over budget: 20 lines, budget 9"* ]]
}

@test "a file copied byte for byte from .framer/templates/ doesn't count against the budget" {
  git -C "$R" checkout -q "$BR"
  cp "$R/.framer/templates/harness/README.md" "$R/harness/README.md"
  printf 'changed\n' >> "$R/harness/run"
  git -C "$R" add harness && git -C "$R" commit -qm more
  git -C "$R" checkout -q main
  chk --budget 50 --templates "$R/.framer/templates"
  [ "$status" -eq 0 ]
  [[ $output == *"lines: 21, budget 50"* ]]
}

# A red log whose break edits only the test's expected value, as four beads
# did in run 7 when a worktree's sut/ never reached the tests (.113).
test_only_break() {
  cat > "$RED" <<'LOG'
Bead: framer-api-orders
Command: FRAMER_BEAD=framer-api-orders harness/run api
Exit: 1
--- break
diff --git a/harness/api/test_orders.py b/harness/api/test_orders.py
--- a/harness/api/test_orders.py
+++ b/harness/api/test_orders.py
@@ -12 +12 @@
-line 12
+assert total == 31
--- output
FAILED harness/api/test_orders.py::test_total_dict_1 - expected 30, got 0
1 failed
LOG
  sed -i 's|^Break: .*|Break: harness/api/test_orders.py:12 expected 31|' "$BRIEF"
}

@test "proof: a Proof that names a SUT line needs the red run's break under sut/" {
  test_only_break
  chk --proof "set sut/total:1 to 0, watch it fail on dict-1, revert"
  [ "$status" -eq 1 ]
  [[ $output == *"mismatch: the bead's Proof names sut/total:1, a SUT line, but the red run changed only harness/api/test_orders.py. Break the SUT under sut/, not the test."* ]]
}

@test "proof: a SUT line named by its file alone counts, as does a Target line" {
  test_only_break
  chk --proof "set total:1 to 0, watch it fail, revert"
  [ "$status" -eq 1 ]
  [[ $output == *"Proof names total:1, a SUT line"* ]]
  # A file deeper under sut/, as run 7's __main__.py:420 was.
  git -C "$R" checkout -q "$BR"
  mkdir -p "$R/sut/app" && echo x > "$R/sut/app/__main__.py"
  git -C "$R" add sut && git -C "$R" commit -qm app
  git -C "$R" checkout -q main
  chk --proof "flip >= at __main__.py:1, watch it fail, revert"
  [ "$status" -eq 1 ]
  [[ $output == *"Proof names __main__.py:1, a SUT line"* ]]
  chk --proof "apply the surviving mutant, watch it fail, revert" --target "sut/total:1"
  [ "$status" -eq 1 ]
  [[ $output == *"names sut/total:1, a SUT line"* ]]
}

@test "proof: a break under sut/ passes a Proof that names a SUT line" {
  chk --proof "set sut/total:1 to 0, watch it fail on dict-1, revert"
  [ "$status" -eq 0 ]
  [[ $output == *"ok: brief matches the red run"* ]]
}

@test "proof: a Proof with no SUT line takes a break in the test" {
  test_only_break
  chk --proof "change the expected total, watch it fail on dict-1, revert"
  [ "$status" -eq 0 ]
  # A path:line outside sut/ that names no SUT file isn't a SUT line.
  chk --proof "change harness/api/test_orders.py:12, watch it fail, revert"
  [ "$status" -eq 0 ]
}

# A capability that only copies the templates setup ships (testFramer-own.146).
template_cap() {
  git -C "$R" checkout -q -b bead/framer-cap-entry main
  cp "$R/.framer/templates/harness/README.md" "$R/harness/README.md"
  printf 'results/\n' > "$R/.framer/templates/harness/.gitignore"
  cp "$R/.framer/templates/harness/.gitignore" "$R/harness/.gitignore"
  git -C "$R" add harness && git -C "$R" commit -qm entry
  git -C "$R" checkout -q main
}
cap() { run bash "$CHECK" --brief "$BRIEF" --red "$RED" --repo "$R" --branch bead/framer-cap-entry --kind capability --templates "$R/.framer/templates" "$@"; }

@test "template: a capability of only template copies names each cmp and the copy" {
  template_cap
  cap
  [[ $output == *"template: harness/README.md cmp identical to .framer/templates/harness/README.md"* ]]
  [[ $output == *"template: harness/.gitignore cmp identical to .framer/templates/harness/.gitignore"* ]]
  [[ $output == *"template copy: 2 files cmp identical to their templates"* ]]
}

@test "template: one changed byte or an extra file means no template copy" {
  template_cap
  git -C "$R" checkout -q bead/framer-cap-entry
  printf 'two\n' >> "$R/harness/README.md"
  git -C "$R" add harness && git -C "$R" commit -qm byte && git -C "$R" checkout -q main
  cap
  [[ $output == *"template: harness/README.md differs from .framer/templates/harness/README.md"* ]]
  [[ $output != *"template copy:"* ]]
  git -C "$R" checkout -q bead/framer-cap-entry
  cp "$R/.framer/templates/harness/README.md" "$R/harness/README.md"
  printf 'x\n' > "$R/harness/extra.sh"
  git -C "$R" add harness && git -C "$R" commit -qm extra && git -C "$R" checkout -q main
  cap
  [[ $output == *"template: harness/extra.sh has no template"* ]]
  [[ $output != *"template copy:"* ]]
}

@test "template: a test bead prints no template lines" {
  template_cap
  run bash "$CHECK" --brief "$BRIEF" --red "$RED" --repo "$R" --branch bead/framer-cap-entry --templates "$R/.framer/templates"
  [[ $output != *"template"* ]]
}
