#!/usr/bin/env bats
# Tests for provenance.py, which reads the provenance block each harness
# test carries (Driver, Proves, Oracle, Kind) and holds a bead's new tests
# to it and to the assertion floor before the gate shows Frank the bead.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  P="$BATS_TEST_DIRNAME/provenance.py"
  R="$BATS_TEST_TMPDIR/root"
  BR=bead/framer-api-orders
  git init -q -b main "$R"
  mkdir -p "$R/harness/api" "$R/.framer"
  cat > "$R/harness/api/test_old.py" <<'PY'
def test_old_one():
    assert 1 == 1
PY
  cat > "$R/.framer/stakes.md" <<'MD'
# Stakes, one line each
Orders must never spend more than the balance
Refunds put stock back
MD
  cat > "$R/.framer/expectations.md" <<'MD'
### doc-3
Claim: an order the balance can't cover gets 402
### char-api-1
Claim: the list is sorted by id
### dict-1
Claim: the walk-through buys one coffee
MD
  git -C "$R" add -A && git -C "$R" commit -qm base
  git -C "$R" checkout -q -b "$BR"
}

commit() { git -C "$R" add -A && git -C "$R" commit -qm "$1"; git -C "$R" checkout -q main; }
chk() { run python3 "$P" check --repo "$R" --branch "$BR" --framer "$R/.framer" "$@"; }

good_py() {
  cat > "$R/harness/api/test_orders.py" <<'PY'
import pytest


def test_order_over_balance_gets_402(client):
    """An order the balance can't cover is refused.

    Driver: stake 1, doc-3
    Proves: five coffees on a 1000 cent balance get 402
    Oracle: doc-3
    Kind: spec
    """
    r = client.post("/orders", json={"quantity": 5})
    assert r.status_code == 402


class TestList:
    def test_sorted(self, client):
        """Driver: hole sut/kiosk/products.py:10-14
        Proves: products come back sorted by id
        Oracle: char-api-1
        Kind: characterization
        """
        with pytest.raises(KeyError):
            client.get("/products")["missing"]
PY
}

@test "check: new Python tests with a full block and an assertion pass" {
  good_py
  commit orders
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"ok: 2 new tests carry provenance and an assertion"* ]]
}

@test "check: a new test with no docstring fails for each missing field" {
  good_py
  cat >> "$R/harness/api/test_orders.py" <<'PY'


def test_bare(client):
    assert client.get("/health").status_code == 200
PY
  commit orders
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"provenance: harness/api/test_orders.py:"*" test_bare: no Driver line"* ]]
  [[ $output == *"test_bare: no Kind line"* ]]
  ! grep -qE '^(provenance|assertion): .*test_order_over_balance_gets_402' <<<"$output"
}

@test "check: a new test with no assertion fails the floor" {
  good_py
  cat >> "$R/harness/api/test_orders.py" <<'PY'


def test_calls_only(client):
    """Driver: stake 2
    Proves: a refund runs
    Oracle: doc-3
    Kind: spec
    """
    client.post("/refunds", json={"order": 1})
PY
  commit orders
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"assertion: harness/api/test_orders.py:"*" test_calls_only: no assertion"* ]]
}

@test "check: an assert-style call or a local helper that asserts counts" {
  cat > "$R/harness/api/test_more.py" <<'PY'
from unittest import mock


def _check_total(r, want):
    assert r.json()["total"] == want


def test_helper(client):
    """Driver: stake 1
    Proves: the total is 500
    Oracle: doc-3
    Kind: spec
    """
    _check_total(client.post("/orders"), 500)


def test_mock_call(client):
    """Driver: survivor kiosk.orders.x_place_order__mutmut_4
    Proves: the db is written once
    Oracle: doc-3
    Kind: spec
    """
    m = mock.Mock()
    m.assert_called_once()
PY
  commit more
  chk
  [ "$status" -eq 0 ]
}

@test "check: a bad Kind, a bad Driver and an unknown entry are named" {
  cat > "$R/harness/api/test_bad.py" <<'PY'
def test_bad(client):
    """Driver: because I felt like it
    Proves: something
    Oracle: doc-99
    Kind: regression
    """
    assert True
PY
  commit bad
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"test_bad: Kind is 'regression', not spec or characterization"* ]]
  [[ $output == *"test_bad: Driver 'because I felt like it' isn't a stake, entry, hole, survivor, probe, hotspot, dict or pick intent-<entry>"* ]]
  [[ $output == *"test_bad: Oracle cites doc-99, which expectations.md doesn't hold"* ]]
}

@test "check: stake numbers must exist, and spec needs a dict, doc or inv entry" {
  cat > "$R/harness/api/test_stake.py" <<'PY'
def test_stake(client):
    """Driver: stake 7
    Proves: something
    Oracle: char-api-1
    Kind: spec
    """
    assert True
PY
  commit stake
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"test_stake: Driver names stake 7, and stakes.md has 2"* ]]
  [[ $output == *"test_stake: Kind spec, but Oracle cites no dict, doc or inv entry"* ]]
}

@test "check: an old test without a block is left alone, a renamed one isn't" {
  cat >> "$R/harness/api/test_old.py" <<'PY'


def test_new_here():
    """Driver: dict-1
    Proves: the walk-through works
    Oracle: dict-1
    Kind: spec
    """
    assert 2 == 2
PY
  commit add
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"ok: 1 new tests"* ]]
}

@test "check: Go, JS and bats tests read comment blocks, per test" {
  mkdir -p "$R/harness/unit"
  cat > "$R/harness/unit/sum_test.go" <<'GO'
package sum

import "testing"

// Driver: stake 1
// Proves: a sum of two lines is their total
// Oracle: doc-3
// Kind: spec
func TestSum(t *testing.T) {
	if Sum(1, 2) != 3 {
		t.Errorf("got %d", Sum(1, 2))
	}
}

func TestNoBlock(t *testing.T) {
	Sum(1, 2)
}
GO
  cat > "$R/harness/unit/range.test.ts" <<'TS'
import { normalize } from "../../sut/src/range";

// Driver: doc-3
// Proves: a nested range keeps the outer end
// Oracle: doc-3
// Kind: spec
test("nested range", () => {
  expect(normalize([[0, 10], [2, 3]])).toEqual([[0, 10]]);
});

test("no block", () => {
  normalize([]);
});
TS
  # bats rewrites a line that starts with @test, even in a heredoc.
  printf '%s\n' '# Driver: stake 2' '# Proves: a bad file is skipped' '# Oracle: doc-3' '# Kind: spec' \
    '@test "skips a bad file" {' '  run ./tally bad.txt' '  [ "$status" -eq 0 ]' '}' > "$R/harness/unit/cli.bats"
  commit langs
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"harness/unit/sum_test.go:"*" TestNoBlock: no Driver line"* ]]
  [[ $output == *"TestNoBlock: no assertion"* ]]
  [[ $output == *"harness/unit/range.test.ts:"*" no block: no Driver line"* ]]
  [[ $output == *"no block: no assertion"* ]]
  ! grep -qE '^(provenance|assertion): .*(TestSum|nested range):' <<<"$output"
  [[ $output != *"skip: harness/unit/cli.bats"* ]]
  ! grep -qE '^(provenance|assertion): .*skips a bad file:' <<<"$output"
}

@test "check: a test file in a language it can't read is named, not failed" {
  mkdir -p "$R/harness/e2e"
  echo '*** Test Cases ***' > "$R/harness/e2e/walk_test.robot"
  good_py
  commit robot
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"skip: harness/e2e/walk_test.robot: no provenance check for this language"* ]]
}

@test "check: no branch exits 2" {
  run python3 "$P" check --repo "$R" --branch nope
  [ "$status" -eq 2 ]
}

@test "list: one row per test in a tree, with its fields and an assertion count" {
  good_py
  commit orders
  git -C "$R" checkout -q "$BR"
  run python3 "$P" list "$R" harness
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'file\tline\ttest\tdriver\tproves\toracle\tkind\tasserts' ]
  [[ $output == *$'harness/api/test_orders.py\t4\ttest_order_over_balance_gets_402\tstake 1, doc-3\tfive coffees on a 1000 cent balance get 402\tdoc-3\tspec\t1'* ]]
  [[ $output == *$'harness/api/test_orders.py\t17\tTestList::test_sorted\thole sut/kiosk/products.py:10-14'* ]]
  [[ $output == *$'harness/api/test_old.py\t1\ttest_old_one\t\t\t\t\t1'* ]]
}

# testFramer-own.112: Frank's answer to an intent pick is the oracle for a
# behavior no doc states. The planner names it as "pick intent-<entry>" on
# Driver, and the test is spec, since Frank stated the intent. picks.md is
# written after the commit, since commit() checks out main.
intent_py() {
  cat > "$R/harness/api/test_hex.py" <<PY
def test_hex_refused(client):
    """Driver: pick intent-char-api-1
    Proves: a hex value is refused as not a number
    Oracle: char-api-1
    Kind: $1
    """
    assert client.get("/sum?x=0x1p4").status_code == 400
PY
}

intent_pick() {
  printf '## intent-char-api-1\nKind: intent\nQ: q\nOptions: refuse, accept, ask\nRec: refuse [claude]\nPick: %s\n' "$1" > "$R/.framer/picks.md"
}

@test "check: a pick intent driver backs a spec test once Frank answered it" {
  intent_py spec
  commit hex
  intent_pick 'refuse [frank]'
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"ok: 1 new tests"* ]]
}

@test "check: a pick intent driver fails while open, answered ask, or missing" {
  intent_py spec
  commit hex
  intent_pick ''
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"Driver names pick intent-char-api-1, which Frank hasn't answered"* ]]
  intent_pick 'ask [frank]'
  chk
  [[ $output == *"Driver names pick intent-char-api-1, answered ask, so no test pins it"* ]]
  rm "$R/.framer/picks.md"
  chk
  [[ $output == *"Driver names pick intent-char-api-1, which picks.md doesn't hold"* ]]
}

@test "check: Kind spec on a char oracle with no pick driver still fails" {
  cat > "$R/harness/api/test_hex.py" <<'PY'
def test_hex_refused(client):
    """Driver: stake 1
    Proves: a hex value is refused
    Oracle: char-api-1
    Kind: spec
    """
    assert client.get("/sum?x=0x1p4").status_code == 400
PY
  commit hex
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"Kind spec, but Oracle cites no dict, doc or inv entry and Driver names no answered intent pick"* ]]
}

# testFramer-own.116: two picks on one Driver line, comma separated.
@test "check: two pick intent drivers on one line both count" {
  cat > "$R/harness/api/test_two.py" <<'PY'
def test_two_picks(client):
    """Driver: pick intent-doc-3, pick intent-char-api-1
    Proves: a hex value is refused
    Oracle: doc-3
    Kind: spec
    """
    assert client.get("/sum?x=0x1p4").status_code == 400
PY
  commit two
  printf '## intent-doc-3\nPick: doc [frank]\n## intent-char-api-1\nPick: refuse [frank]\n' > "$R/.framer/picks.md"
  chk
  [ "$status" -eq 0 ]
  [[ $output != *"intent-doc-3,"* ]]
  [[ $output == *"ok: 1 new tests"* ]]
}

# testFramer-own.114: a test that pins a real bug uses pytest's strict
# marker, with the entry id and "real bug" in its reason. A bare
# pytest.xfail() call or a loose marker passes once the bug is fixed.
bug_py() {
  cat > "$R/harness/api/test_bug.py" <<PY
import pytest


$1
def test_bug(client):
    """Driver: doc-3
    Proves: an order over the balance gets 402
    Oracle: doc-3
    Kind: spec
    """
    $2
    assert client.post("/orders").status_code == 402
PY
}

@test "check: a strict xfail marker citing the entry and real bug passes" {
  bug_py '@pytest.mark.xfail(strict=True, reason="doc-3 real bug: 200 today")' 'pass'
  commit bug
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"ok: 1 new tests"* ]]
}

@test "check: a bare pytest.xfail() call in a test fails" {
  bug_py '' 'pytest.xfail("doc-3 real bug")'
  commit bug
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"provenance: harness/api/test_bug.py:"*" test_bug: bare pytest.xfail() call, which passes once the bug is fixed. Use @pytest.mark.xfail(strict=True, reason=\"<entry> real bug\")"* ]]
}

@test "check: an xfail marker that isn't strict, or cites no entry or real bug, fails" {
  bug_py '@pytest.mark.xfail(reason="doc-3 real bug")' 'pass'
  commit bug
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"test_bug: xfail marker isn't strict=True"* ]]
  git -C "$R" checkout -q "$BR"
  bug_py '@pytest.mark.xfail(strict=True, reason="broken")' 'pass'
  commit reason
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"test_bug: xfail reason doesn't cite an entry and \"real bug\""* ]]
  [[ $output != *"isn't strict"* ]]
}

# The gate routes a bead to Frank's live read when a new test pins a real
# bug or is a characterization (testFramer-own.120). check names each on an
# info line that never fails it.
@test "check: a strict xfail test gets an xfail: line, and the check still passes" {
  bug_py '@pytest.mark.xfail(strict=True, reason="doc-3 real bug: 200 today")' 'pass'
  commit bug
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"xfail: harness/api/test_bug.py:5 test_bug: strict expected failure, pins a real bug"* ]]
  [[ $output == *"ok: 1 new tests"* ]]
}

@test "check: a new characterization test gets a char: line with its Driver" {
  good_py
  commit orders
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"char: harness/api/test_orders.py:"*" TestList::test_sorted: Driver hole sut/kiosk/products.py:10-14"* ]]
  [[ $output != *"char: harness/api/test_orders.py:"*" test_order_over_balance_gets_402"* ]]
  [[ $output != *xfail:* ]]
}

# A [frank] tag in the worker's brief needs a [frank] line in picks.md or
# the bead's notes behind it. In run 7 a brief tagged a planner line [frank].
frank_brief() {
  mkdir -p "$R/.framer/briefs"
  printf 'Proves: x\nOracle: doc-3\nGuesses: %s\n' "$1" > "$R/.framer/briefs/framer-api-orders.md"
}

@test "check: a [frank] tag in the brief that nothing backs fails" {
  good_py
  commit orders
  frank_brief 'failures are real bugs, not marked xfail [frank]'
  : > "$BATS_TEST_TMPDIR/notes"
  chk --notes "$BATS_TEST_TMPDIR/notes"
  [ "$status" -eq 1 ]
  [[ $output == *"provenance: .framer/briefs/framer-api-orders.md:3: [frank] tag that no [frank] line in picks.md or the notes backs"* ]]
}

@test "check: a [frank] tag backed by a note, or a pick Frank answered, passes" {
  good_py
  commit orders
  frank_brief 'mark it strict xfail [frank]'
  echo '[frank] rework: mark it strict xfail' > "$BATS_TEST_TMPDIR/notes"
  chk --notes "$BATS_TEST_TMPDIR/notes"
  [ "$status" -eq 0 ]
  frank_brief 'intent-doc-3 holds the doc [frank]'
  : > "$BATS_TEST_TMPDIR/notes"
  printf '## intent-doc-3\nPick: doc [frank]\n' > "$R/.framer/picks.md"
  chk --notes "$BATS_TEST_TMPDIR/notes"
  [ "$status" -eq 0 ]
  [[ $output == *"ok: 2 new tests"* ]]
}

@test "check: with no --notes, a [frank] tag in the brief is named as skipped" {
  good_py
  commit orders
  frank_brief 'not marked xfail [frank]'
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"skip: .framer/briefs/framer-api-orders.md: [frank] tags not checked, no --notes"* ]]
}

# testFramer-own.121: a Kind spec test's oracle has to back what it
# asserts. check compares the literal values each assertion holds (a status
# or exit code, a message, a number) with the Claim of each Oracle entry,
# and prints a backed:, unbacked: or unclear: line. None fails the check.
# route.sh stops the auto merge on the last two.
spec_py() {
  cat > "$R/harness/api/test_spec.py" <<PY
def test_spec(client):
    """Driver: stake 1
    Proves: x
    Oracle: $1
    Kind: spec
    """
    r = client.post("/orders", json={"quantity": 5})
    $2
PY
}

@test "check: a spec test that asserts a value its oracle entry names is backed" {
  spec_py doc-3 'assert r.status_code == 402'
  commit spec
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"backed: harness/api/test_spec.py:1 test_spec: doc-3 names 402"* ]]
  [[ $output != *unbacked:* ]]
  [[ $output == *"ok: 1 new tests"* ]]
}

@test "check: a message string the oracle quotes backs it, either way round" {
  spec_py doc-4 'assert "error: No such file: x.txt" in r.text'
  commit spec
  cat >> "$R/.framer/expectations.md" <<'MD'
### doc-4
Claim: a missing file prints `No such file` and exits 2.
Source: sut/README.md:9
MD
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"backed: harness/api/test_spec.py:1 test_spec: doc-4 names No such file"* ]]
}

@test "check: a spec test whose values its oracle entry never names is unbacked" {
  spec_py doc-13 'assert r.json()["size"] == 1048576'
  commit spec
  cat >> "$R/.framer/expectations.md" <<'MD'
### doc-13
Claim: sizes print in MB, such as 3 MB for a 3 MB file.
MD
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"unbacked: harness/api/test_spec.py:1 test_spec: asserts 1048576, which doc-13 doesn't name"* ]]
}

# testFramer-own.163: run 9 held a test to the second oracle it cited, a
# docstring with no value, though the first named the exact text.
@test "check: a test is backed when any Oracle entry it cites backs it" {
  spec_py 'doc-3, doc-5' 'assert r.status_code == 402'
  commit spec
  cat >> "$R/.framer/expectations.md" <<'MD'
### doc-5
Claim: the export writes 12 files.
### doc-7
Claim: orders are refused politely.
MD
  chk
  [[ $output == *"backed: harness/api/test_spec.py:1 test_spec: doc-3 names 402"* ]]
  [[ $output != *unbacked:* ]]
  git -C "$R" checkout -q "$BR"
  spec_py 'doc-7, doc-3' 'assert r.status_code == 402'
  recommit spec2
  chk
  [[ $output == *"backed: harness/api/test_spec.py:1 test_spec: doc-3 names 402"* ]]
  [[ $output != *unclear:* ]]
}

@test "check: no cited entry backing it is still unbacked" {
  spec_py 'doc-5, doc-7' 'assert r.status_code == 402'
  commit spec
  cat >> "$R/.framer/expectations.md" <<'MD'
### doc-5
Claim: the export writes 12 files.
### doc-7
Claim: orders are refused politely.
MD
  chk
  [[ $output == *"unbacked: harness/api/test_spec.py:1 test_spec: asserts 402, which doc-5 doesn't name"* ]]
}

@test "check: an Open: line on any cited entry stops it, though another backs it" {
  spec_py 'doc-3, doc-6' 'assert r.status_code == 402'
  commit spec
  cat >> "$R/.framer/expectations.md" <<'MD'
### doc-6
Claim: an order over the balance gets 402.
Open: does a zero balance count?
MD
  chk
  [[ $output == *"unbacked: harness/api/test_spec.py:1 test_spec: doc-6 has an Open: line, so it can't back a test"* ]]
}

@test "check: a value inside a negated compare is held to the oracle" {
  spec_py doc-8 'assert not [m for m in r.json()["log"] if "--enrich" in m]'
  commit spec
  printf '### doc-8\nClaim: an empty db warns the user to try --enrich.\n' >> "$R/.framer/expectations.md"
  chk
  [[ $output == *"backed: harness/api/test_spec.py:1 test_spec: doc-8 names --enrich"* ]]
}

@test "check: a number matches the Claim across formats" {
  spec_py 'doc-9, doc-10, doc-11' 'assert r.json() == [1048576, 2.5, 1200000]'
  commit spec
  cat >> "$R/.framer/expectations.md" <<'MD'
### doc-9
Claim: "1MB" is 1,048,576 bytes.
### doc-10
Claim: a megabyte is 1024**2 bytes, and a half-step is 2.50.
### doc-11
Claim: the cap is 1_200_000 or 1.2e6 rows.
MD
  chk
  [[ $output == *"backed: harness/api/test_spec.py:1 test_spec: doc-9 names 1,048,576, doc-10 names 1024**2, 2.50, doc-11 names 1_200_000"* ]]
  git -C "$R" checkout -q "$BR"
  spec_py doc-12 'assert r.json() == 1048576'
  recommit spec2
  printf '### doc-12\nClaim: version 1.1048576 ships 10485760 bytes.\n' >> "$R/.framer/expectations.md"
  chk
  [[ $output == *"unbacked: harness/api/test_spec.py:1 test_spec: asserts 1048576, which doc-12 doesn't name"* ]]
}

# A property relates a call to its own input, so it holds no literal value.
# It backs an entry whose Claim states that relation: the Claim names the
# function, and each conversion, predicate and character the assertion uses.
prop_py() {
  cat > "$R/harness/api/test_prop.py" <<PY
from hypothesis import given, strategies as st

from kiosk.size import parse_size, clean_name


@given($1)
def test_prop(x):
    """Driver: $2
    Proves: x
    Oracle: $2
    Kind: spec
    """
    $3
PY
}

# The entries go in after the first commit, since commit returns to main.
prop_entries() {
  cat >> "$R/.framer/expectations.md" <<'MD'
### inv-1
Claim: parse_size of a plain digit string returns that integer, and "1MB" returns 1048576.
### doc-20
Claim: clean_name returns only alphanumerics, underscores or hyphens.
MD
}

# Commit a second version of the bead's test, keeping the work tree's .framer.
recommit() { git -C "$R" add harness && git -C "$R" commit -qm "$1" && git -C "$R" checkout -q main; }

@test "check: a property assertion backs an entry whose Claim states it" {
  prop_py 'st.integers(min_value=0)' 'inv-1' 'assert parse_size(str(x)) == x'
  commit prop
  prop_entries
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"backed: harness/api/test_prop.py:7 test_prop: inv-1 states parse_size(str(x)) == x"* ]]
  git -C "$R" checkout -q "$BR"
  prop_py 'st.from_regex(r"[0-9]+", fullmatch=True)' 'inv-1' 'assert parse_size(x) == int(x)'
  recommit prop2
  chk
  [[ $output == *"backed: harness/api/test_prop.py:7 test_prop: inv-1 states parse_size(x) == int(x)"* ]]
}

@test "check: a character property backs an entry when the Claim and the pick name each character" {
  prop_py 'st.text()' 'doc-20, pick intent-doc-20' 'out = clean_name(x)
    assert "/" not in out
    assert all(c.isalnum() or c in "-_." for c in out)'
  sed -i 's/^    Oracle: doc-20, pick intent-doc-20$/    Oracle: doc-20/' "$R/harness/api/test_prop.py"
  commit prop
  prop_entries
  cat >> "$R/.framer/picks.md" <<'MD'
## intent-doc-20
Kind: intent
Options: doc, code, ask
If doc: tests assert no "." in the output.
If code: tests assert clean_name("a.b") is 'a.b'. A user sees dots kept.
Pick: code [frank]
MD
  chk
  [[ $output == *"backed: harness/api/test_prop.py:7 test_prop: doc-20 states all(c.isalnum() or c in '-_.' for c in out)"* ]]
}

@test "check: a property the Claim doesn't state stays unclear" {
  prop_py 'st.text()' 'doc-20' 'assert clean_name(x.encode("utf-8")) == clean_name(x)'
  commit prop
  prop_entries
  chk
  [[ $output == *"unclear: harness/api/test_prop.py:7 test_prop: the assertions hold no value to compare with doc-20"* ]]
  git -C "$R" checkout -q "$BR"
  prop_py 'st.text()' 'doc-20' 'out = clean_name(x)
    assert all(c.isalnum() or c in "-_." for c in out)'
  recommit prop2
  chk
  [[ $output == *"unclear: harness/api/test_prop.py:7 test_prop: doc-20 names no value, so its words can't be held to -_."* ]]
}

# testFramer-own.186: run 11's unit runner cited doc-4, which names
# readable_to_bytes, and its docstring, which says "string". Together they
# state the property, though neither does alone.
@test "check: a property two cited oracles state together is backed" {
  prop_py 'st.integers(min_value=0)' 'doc-21, doc-22' 'assert clean_name(str(x)) == x'
  commit prop
  printf '### doc-21\nClaim: clean_name turns 7 into 7.\n### doc-22\nClaim: it reads a string.\n' >> "$R/.framer/expectations.md"
  chk
  [[ $output == *"backed: harness/api/test_prop.py:7 test_prop: doc-21 and doc-22 state clean_name(str(x)) == x"* ]]
}

# A plain test's local is its expected value, and the test never hands the
# call that value outside the assertion, so no rule backs it (.186).
@test "check: a plain test with no generated input states nothing" {
  cat > "$R/harness/api/test_prop.py" <<'PY'
from kiosk.size import parse_size


def test_prop():
    """Driver: inv-1
    Proves: x
    Oracle: inv-1
    Kind: spec
    """
    n = 7
    assert parse_size(str(n)) == n
PY
  commit prop
  printf '### inv-1\nClaim: parse_size of a plain digit string returns that integer.\n' >> "$R/.framer/expectations.md"
  chk
  [[ $output == *"unclear: harness/api/test_prop.py:4 test_prop: inv-1 names no value, so its words can't be held to 7"* ]]
}

@test "check: an oracle entry with an Open: line is unbacked" {
  spec_py doc-6 'assert r.status_code == 402'
  commit spec
  cat >> "$R/.framer/expectations.md" <<'MD'
### doc-6
Claim: an order over the balance gets 402.
Open: does a zero balance count?
MD
  chk
  [[ $output == *"unbacked: harness/api/test_spec.py:1 test_spec: doc-6 has an Open: line, so it can't back a test"* ]]
}

@test "check: an assertion with no literal value leaves the oracle unclear" {
  spec_py doc-3 'assert r.ok is not True or r.json() == r.json()'
  commit spec
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"unclear: harness/api/test_spec.py:1 test_spec: the assertions hold no value to compare with doc-3"* ]]
}

@test "check: a claim with no value to match leaves the oracle unclear" {
  cat > "$R/harness/api/test_spec.py" <<'PY'
def test_spec(client):
    """Driver: pick intent-char-api-1
    Proves: x
    Oracle: char-api-1
    Kind: spec
    """
    assert [p["id"] for p in client.get("/products").json()] == [1, 2, 3]
PY
  commit spec
  printf '## intent-char-api-1\nPick: refuse [frank]\n' > "$R/.framer/picks.md"
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"unclear: harness/api/test_spec.py:1 test_spec: char-api-1 names no value, so its words can't be held to 2, 3"* ]]
}

# testFramer-own.186: run 11 stopped tests that hold values built from
# their own input to a rule the entry states in words. Such a value backs
# the entry. A value the SUT made, or one the test only names on the
# expected side, still leaves it unclear.
own_py() {
  cat > "$R/harness/api/test_own.py" <<PY
def test_own(client):
    """Driver: doc-30
    Proves: x
    Oracle: doc-30
    Kind: spec
    """
    $1
PY
}
# The entries go in after the first commit, since commit returns to main.
own_entry() {
  printf '### doc-30\nClaim: an order keeps the name and note it was given, and drops markup.\n' >> "$R/.framer/expectations.md"
  printf '### doc-31\nClaim: an empty order warns "try --enrich".\n' >> "$R/.framer/expectations.md"
}

@test "check: a value the test passes in and asserts back is backed by a rule in words" {
  own_py 'r = client.post("/orders", json={"name": "Ann Lee", "note": "hi<b>x</b><br>ok"})
    assert r.json()["name"] == "Ann Lee"
    assert r.json()["note"] == "hix<br>ok"
    assert "<b>" not in r.text'
  commit own
  own_entry
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"backed: harness/api/test_own.py:1 test_own: doc-30 states a rule, and the test holds its own input to it (Ann Lee, hix<br>ok, <b>)"* ]]
}

@test "check: a value from local data the test unpacks and passes in is its own input" {
  own_py 'rows = [("1", "Ann Lee"), ("2", "Bo")]
    r = client.post("/orders", json=rows)
    first, second = rows
    assert r.json()[first[0]] == first[1]'
  commit own
  own_entry
  chk
  [[ $output == *"backed: harness/api/test_own.py:1 test_own: doc-30 states a rule, and the test holds its own input to it (Ann Lee)"* ]]
}

@test "check: a value the SUT changed, or only partly from the input, stays unclear" {
  own_py 'r = client.post("/orders", json={"name": "ann lee", "note": "Ann"})
    assert r.json()["name"] == "Ann Lee"'
  commit own
  own_entry
  chk
  [[ $output == *"unclear: harness/api/test_own.py:1 test_own: doc-30 names no value, so its words can't be held to Ann Lee"* ]]
  git -C "$R" checkout -q "$BR"
  own_py 'r = client.post("/orders", json={"name": "Ann"})
    assert r.json()["name"] == "Ann Lee"'
  recommit own2
  chk
  [[ $output == *"unclear: harness/api/test_own.py:1 test_own: doc-30 names no value"* ]]
}

@test "check: an expected value bound to a local the call never gets stays unclear" {
  own_py 'want = "Ann Lee"
    r = client.post("/orders", json={"name": "x"})
    assert r.json()["name"] == want'
  commit own
  own_entry
  chk
  [[ $output == *"unclear: harness/api/test_own.py:1 test_own: doc-30 names no value, so its words can't be held to Ann Lee"* ]]
}

@test "check: one value the SUT made keeps it unclear, though the rest came from the input" {
  own_py 'r = client.post("/orders", json={"name": "Ann Lee"})
    assert r.json()["name"] == "Ann Lee"
    assert r.json()["id"] == "ord-17"'
  commit own
  own_entry
  chk
  [[ $output == *"unclear: harness/api/test_own.py:1 test_own: doc-30 names no value, so its words can't be held to Ann Lee, ord-17"* ]]
}

@test "check: a literal the test filters output on isn't one it put in" {
  own_py 'r = client.post("/orders", json={})
    line = next(l for l in r.json()["log"] if "Exported 3 chats" in l)
    assert line == "Exported 3 chats"'
  commit own
  own_entry
  chk
  [[ $output == *"unclear: harness/api/test_own.py:1 test_own: doc-30 names no value, so its words can't be held to Exported 3 chats"* ]]
}

@test "check: a message a test filters records on, then asserts, is held to the oracle" {
  own_py 'r = client.post("/orders", json={})
    hits = [m for m in r.json()["log"] if "try --enrich" in m]
    assert len(hits) == 1'
  sed -i 's/doc-30/doc-31/' "$R/harness/api/test_own.py"
  commit own
  own_entry
  chk
  [[ $output == *"backed: harness/api/test_own.py:1 test_own: doc-31 names try --enrich"* ]]
}

@test "check: a characterization test gets no oracle line, and no --framer means none" {
  good_py
  commit orders
  chk
  [[ $output != *"TestList::test_sorted: char-api-1"* ]]
  [[ $output != *"unclear: "*"TestList"* ]]
  run python3 "$P" check --repo "$R" --branch "$BR"
  [ "$status" -eq 0 ]
  [[ $output != *backed:* && $output != *unclear:* ]]
}

@test "check: a bats spec test is held by the literals on its assertion lines" {
  mkdir -p "$R/harness/e2e"
  # bats rewrites a line that starts with @test, even in a heredoc.
  printf '%s\n' '# Driver: stake 1' '# Proves: an order over the balance is refused' '# Oracle: doc-3' \
    '# Kind: spec' '@test "refuses an order" {' '  run ./kiosk order 5' '  [ "$status" -eq 402 ]' '}' > "$R/harness/e2e/cli.bats"
  commit bats
  chk
  [[ $output == *"backed: harness/e2e/cli.bats:5 refuses an order: doc-3 names 402"* ]]
}

# testFramer-own.129: a .hurl file is one test. Its provenance block is the
# comment block before the first request, and each HTTP status line and
# [Asserts] line is an assertion. [Captures] lines aren't.
hurl() {
  mkdir -p "$R/harness/e2e"
  cat > "$R/harness/e2e/order_refund.hurl"
}

@test "check: a new .hurl test with a block and asserts passes, and its values are held to the oracle" {
  hurl <<'HURL'
# Driver: stake 2
# Proves: an order over the balance gets 402
# Oracle: doc-3
# Kind: spec
POST {{base}}/orders
{"quantity": 5}
HTTP 402
[Asserts]
jsonpath "$.error" == "balance too low"
HURL
  commit hurl
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"ok: 1 new tests"* ]]
  [[ $output == *"backed: harness/e2e/order_refund.hurl:5 order_refund.hurl: doc-3 names 402"* ]]
  [[ $output != *skip:* ]]
}

@test "check: a .hurl test with captures and no asserts fails the floor" {
  hurl <<'HURL'
# Driver: stake 2
# Proves: a refund runs
# Oracle: doc-3
# Kind: spec
POST {{base}}/orders
HTTP *
[Captures]
order_id: jsonpath "$.id"
HURL
  commit hurl
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"assertion: harness/e2e/order_refund.hurl:5 order_refund.hurl: no assertion"* ]]
}

@test "check: a .hurl test with no block fails each field" {
  hurl <<'HURL'
GET {{base}}/health
HTTP 200
HURL
  commit hurl
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"provenance: harness/e2e/order_refund.hurl:1 order_refund.hurl: no Driver line"* ]]
}

@test "list: a .hurl file is one row" {
  hurl <<'HURL'
# Driver: stake 2
# Proves: p
# Oracle: doc-3
# Kind: spec
GET {{base}}/a
HTTP 200
GET {{base}}/b
HTTP 404
HURL
  commit hurl
  git -C "$R" checkout -q "$BR"
  run python3 "$P" list "$R" harness
  [[ $output == *$'harness/e2e/order_refund.hurl\t5\torder_refund.hurl\tstake 2\tp\tdoc-3\tspec\t2'* ]]
}

@test "check: a .feature file, and a file the layer's run names, are test files it skips" {
  mkdir -p "$R/harness/e2e" "$R/harness/llm"
  echo 'Feature: refund' > "$R/harness/e2e/refund.feature"
  printf 'cases:\n  - refund\n' > "$R/harness/llm/cases.yaml"
  printf '#!/usr/bin/env bash\nexec ./runner cases.yaml\n' > "$R/harness/llm/run"
  echo '{"x": 1}' > "$R/harness/llm/fixture.json"
  commit more
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"skip: harness/e2e/refund.feature: no provenance check for this language"* ]]
  [[ $output == *"skip: harness/llm/cases.yaml: no provenance check for this language"* ]]
  [[ $output != *fixture.json* ]]
  [[ $output != *"harness/llm/run"* ]]
}

# testFramer-own.186: run 11's three runners stopped live on a pytest.ini
# or requirements.txt the run script names. A config file holds no test.
@test "check: a config file the layer's run names passes with no line, and a test in an unknown language still skips" {
  mkdir -p "$R/harness/unit"
  printf '[pytest]\nxfail_strict = true\n' > "$R/harness/unit/pytest.ini"
  printf 'hypothesis==6.1\n' > "$R/harness/unit/requirements.txt"
  printf '{"name": "h"}\n' > "$R/harness/unit/package.json"
  printf 'echo ok\n' > "$R/harness/unit/smoke.sh"
  printf '#!/usr/bin/env bash\npip install -r requirements.txt\nnpm ci --prefix . # package.json\nnpm i package.json\npytest -c pytest.ini\nbash smoke.sh\n' > "$R/harness/unit/run"
  commit cfg
  chk
  [ "$status" -eq 0 ]
  [[ $output != *pytest.ini* ]]
  [[ $output != *requirements.txt* ]]
  [[ $output != *package.json* ]]
  [[ $output == *"skip: harness/unit/smoke.sh: no provenance check for this language"* ]]
}

@test "check: a Python file the layer's run names, holding no test function, is skipped" {
  mkdir -p "$R/harness/llm"
  printf 'from inspect_ai import task\n\n@task\ndef triage():\n    return None\n' > "$R/harness/llm/triage_eval.py"
  printf '#!/usr/bin/env bash\nexec inspect eval triage_eval.py\n' > "$R/harness/llm/run"
  commit inspect
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"skip: harness/llm/triage_eval.py: a test file with no test it can read"* ]]
}

# testFramer-own.131: test files the gate missed in other profiles. Each one
# is checked, or named on a skip: line with a reason, never "ok: 0".
@test "check: a C# FsCheck property file not named like a test is checked" {
  mkdir -p "$R/harness/unit"
  cat > "$R/harness/unit/CoreProperties.cs" <<'CS'
using FsCheck.Xunit;

public class CoreProperties
{
    // Driver: stake 1
    // Proves: shares add up to the total
    // Oracle: doc-3
    // Kind: spec
    [Property(MaxTest = 1000)]
    public bool SharesAddUpToTheTotal(NonNegativeInt total, PositiveInt people) =>
        Core.Split(total.Get, people.Get).Sum() == total.Get;

    [Property]
    public bool SharesDifferByAtMostOneCent(NonNegativeInt total)
    {
        var shares = Core.Split(total.Get, 3);
        return shares.Max() - shares.Min() <= 1;
    }
}
CS
  printf 'public static class Gen { public static int Pick() => 4; }\n' > "$R/harness/unit/Gen.cs"
  commit csharp
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"provenance: harness/unit/CoreProperties.cs:13 SharesDifferByAtMostOneCent: no Driver line"* ]]
  ! grep -qE '^(provenance|assertion): .*SharesAddUpToTheTotal:' <<<"$output"
  [[ $output != *"SharesDifferByAtMostOneCent: no assertion"* ]]
  [[ $output != *Gen.cs* ]]
}

@test "check: an NUnit [Property] metadata line under [Test] is one test, not two" {
  mkdir -p "$R/harness/unit"
  cat > "$R/harness/unit/OrderTests.cs" <<'CS'
public class OrderTests
{
    // Driver: stake 1
    // Proves: an order over the balance is refused
    // Oracle: doc-3
    // Kind: spec
    [Test]
    [Property("area", "orders")]
    public void RefusesOverBalance()
    {
        Assert.That(Order(5).Status, Is.EqualTo(402));
    }
}
CS
  commit nunit
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"ok: 1 new tests"* ]]
}

@test "check: a Jest test under __tests__ with no .test suffix is checked" {
  mkdir -p "$R/harness/unit/__tests__"
  cat > "$R/harness/unit/__tests__/range.js" <<'JS'
test("no block", () => {
  expect(normalize([])).toEqual([]);
});
JS
  commit jest
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"provenance: harness/unit/__tests__/range.js:1 no block: no Driver line"* ]]
}

@test "check: a Java failsafe *IT test is checked" {
  mkdir -p "$R/harness/it"
  cat > "$R/harness/it/OrderIT.java" <<'JAVA'
class OrderIT {
    // Driver: stake 1
    // Proves: an order over the balance gets 402
    // Oracle: doc-3
    // Kind: spec
    @Test
    void refusesOverBalance() {
        assertEquals(402, post("/orders", 5).status());
    }
}
JAVA
  commit java
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"ok: 1 new tests"* ]]
  [[ $output == *"backed: harness/it/OrderIT.java:6 refusesOverBalance: doc-3 names 402"* ]]
}

promptfoo() {
  mkdir -p "$R/harness/llm"
  cat > "$R/harness/llm/promptfooconfig.yaml"
}

@test "check: each promptfoo test is one test, with its comment block and assert types counted" {
  promptfoo <<'YAML'
description: triage
prompts:
  - '{{message}}'
tests:
  # Driver: stake 1
  # Proves: a double charge is billing
  # Oracle: doc-3
  # Kind: characterization
  - description: double charge
    vars:
      message: I was charged twice!
    assert:
      - type: is-json
      - type: javascript
        value: JSON.parse(output).category === 'billing'
  - vars:
      message: The app crashes.
    assert: [{type: is-json}]
  # Driver: stake 1
  # Proves: a crash is a bug
  # Oracle: doc-3
  # Kind: characterization
  - description: crash
    vars:
      message: crash
YAML
  commit promptfoo
  chk
  [ "$status" -eq 1 ]
  ! grep -qE '^(provenance|assertion): .*double charge:' <<<"$output"
  [[ $output == *"provenance: harness/llm/promptfooconfig.yaml:16 test at line 16: no Driver line"* ]]
  [[ $output != *"test at line 16: no assertion"* ]]
  [[ $output == *"assertion: harness/llm/promptfooconfig.yaml:23 crash: no assertion"* ]]
  git -C "$R" checkout -q "$BR"
  run python3 "$P" list "$R" harness
  [[ $output == *$'harness/llm/promptfooconfig.yaml\t9\tdouble charge\tstake 1\ta double charge is billing\tdoc-3\tcharacterization\t2'* ]]
}

@test "check: promptfoo tests loaded from another file are named on a skip line" {
  promptfoo <<'YAML'
prompts:
  - '{{message}}'
tests: file://cases.csv
YAML
  commit promptfoo
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"skip: harness/llm/promptfooconfig.yaml: promptfoo loads its tests from file://cases.csv, so read them live"* ]]
}

@test "check: a run line that calls Schemathesis is named on a skip line" {
  mkdir -p "$R/harness/api"
  printf '#!/usr/bin/env bash\nexec uvx schemathesis@4.34.2 run openapi.json --url "$BASE"\n' > "$R/harness/api/run"
  commit schemathesis
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"skip: harness/api/run: Schemathesis builds its tests from the schema at run time, so read the run line live"* ]]
}

@test "check: a Schemathesis pytest case that calls call_and_validate has an assertion" {
  cat > "$R/harness/api/test_schema.py" <<'PY'
import schemathesis

schema = schemathesis.openapi.from_path("openapi.json")


@schema.parametrize()
def test_api(case):
    """Driver: stake 1
    Proves: every operation answers inside the schema
    Oracle: char-api-1
    Kind: characterization
    """
    case.call_and_validate()
PY
  commit schemathesis
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"ok: 1 new tests"* ]]
}

# testFramer-own.168: in run 9 stakes.md held no line from Frank, yet gate
# turns said "your stake" and "your merge stake" 7 times, and the stakes lane
# wrote "STAKES: [frank] none yet". A stake is Frank's only when he typed it.
@test "stakes: 'your stake' text with no stake from Frank fails" {
  printf '# Stakes: type one per line\n\n' > "$R/.framer/stakes.md"
  printf 'To weigh [claude]:\n- It covers your stake: every message once.\n- This bears on your merge stake.\n' > "$BATS_TEST_TMPDIR/turn"
  run python3 "$P" stakes --framer "$R/.framer" "$BATS_TEST_TMPDIR/turn"
  [ "$status" -eq 1 ]
  [[ $output == *"turn:2: says \"your stake\", and stakes.md holds no line Frank typed. Name recon's area as [claude]"* ]]
  [[ $output == *"turn:3: says \"your merge stake\", and stakes.md holds no line Frank typed"* ]]
}

@test "stakes: a [frank] tag on a stakes line Frank never typed fails" {
  printf '# Stakes\n' > "$R/.framer/stakes.md"
  printf 'STATUS: done\nLINE: STAKES: [frank] none yet. Then the parse [claude]\n' > "$BATS_TEST_TMPDIR/lane"
  run python3 "$P" stakes --framer "$R/.framer" "$BATS_TEST_TMPDIR/lane"
  [ "$status" -eq 1 ]
  [[ $output == *"lane:2: tags a stake [frank], and stakes.md holds no line Frank typed"* ]]
  printf 'STATUS: done\nLINE: STAKES: none from Frank yet. Then the parse [claude]\n' > "$BATS_TEST_TMPDIR/lane"
  run python3 "$P" stakes --framer "$R/.framer" "$BATS_TEST_TMPDIR/lane"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "stakes: the same words pass once stakes.md holds a line from Frank" {
  printf 'It covers your stake: orders never overspend.\nSTAKES: [frank] Orders must never spend more than the balance\n' > "$BATS_TEST_TMPDIR/turn"
  run python3 "$P" stakes --framer "$R/.framer" "$BATS_TEST_TMPDIR/turn"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "check: a brief that says 'your stake' with no stake from Frank fails" {
  good_py
  sed -i 's/Driver: stake 1, doc-3/Driver: doc-3/' "$R/harness/api/test_orders.py"
  commit orders
  printf '# Stakes\n' > "$R/.framer/stakes.md"
  frank_brief 'none'
  printf 'Why: this covers your output stake.\n' >> "$R/.framer/briefs/framer-api-orders.md"
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"provenance: .framer/briefs/framer-api-orders.md:4: says \"your output stake\", and stakes.md holds no line Frank typed"* ]]
}

# testFramer-1mq.14. A strict xfail says today's code is wrong, so its
# expected value can't be today's behavior. In run demo-qs-1,
# test_greeks_constant said characterization on char-2 while it asserted the
# opposite of char-2, and the report page showed the contradiction.
@test "check: Kind characterization on a strict xfail fails" {
  cat > "$R/harness/api/test_flat.py" <<'PY'
import pytest


@pytest.mark.xfail(strict=True, reason="char-api-1 real bug: unsorted today")
def test_flat(client):
    """Driver: stake 1
    Proves: the list comes back sorted
    Oracle: char-api-1
    Kind: characterization
    """
    assert client.get("/products") == sorted(client.get("/products"))
PY
  commit flat
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"test_flat: Kind characterization, but a strict xfail asserts today's code is wrong, so its expected value isn't today's behavior"* ]]
}

kind_of() {
  (cd "$BATS_TEST_DIRNAME" && python3 -c "
import provenance
f = dict(Driver='$1', Oracle='$2', Kind='$3')
print('|'.join(provenance.kind_from(f, $4, {'intent-char-3': 'nan.', 'intent-char-9': ''})))")
}

@test "kind_from: the kind and the source the evidence supports" {
  # A strict xfail on a char oracle: spec, from the stake, char named as today's behavior.
  run kind_of 'stake 2, stake 3' 'char-2' characterization True
  [ "$output" = "spec|stake 2, a behavior the user said matters. char-2 records what the code does today, which the test says is wrong" ]
  # An answered pick sets the value, not the char entry it cites.
  run kind_of 'stake 2, pick intent-char-3' 'char-3' spec True
  [ "$output" = "spec|the user's answer to intent-char-3: nan" ]
  # A char oracle and no xfail: characterization, from today's code.
  run kind_of 'stake 2' 'char-4' spec False
  [ "$output" = "characterization|char-4, what the code does today" ]
  # A doc cite wins, and an open pick sets nothing.
  run kind_of 'stake 1, pick intent-char-9' 'doc-7, docstring sut/q/stats.py:12' spec True
  [ "$output" = "spec|doc-7, docstring sut/q/stats.py:12" ]
}

# testFramer-6w8.26. Smoke run cc-smoke-2's gate printed "ok: 0 new tests"
# for a node:test file named po-duplicate-msgid-test.js, with a /* */ block
# above each it() inside a describe. So every JS test bead went to a live read.
po_pick() {
  printf '## intent-char-api-1\nKind: intent\nQ: q\nOptions: last, first, ask\nRec: last [claude]\nPick: last [frank]\n' > "$R/.framer/picks.md"
}

@test "check: a node:test file named like the project's, with /* */ blocks over nested it() calls, counts each test" {
  mkdir -p "$R/harness/component"
  cat > "$R/harness/component/po-duplicate-msgid-test.js" <<'JS'
import { describe, it } from 'node:test';
import assert from 'node:assert';

const gettextParser = await import(`${process.env.FRAMER_SUT}/index.js`);

describe('PO Parser', () => {
  describe('duplicate msgid', () => {
    /*
     * Driver: pick intent-char-api-1, hotspot sut/lib/poparser.js
     * Proves: without validation, two entries with the same msgid parse with no error and the last msgstr wins
     * Oracle: char-api-1
     * Kind: spec
     */
    it('should keep the last translation when validation is off', () => {
      let parsed;
      assert.doesNotThrow(() => {
        parsed = gettextParser.po.parse(po);
      });

      assert.deepStrictEqual(parsed.translations[''].x.msgstr, ['last']);
    });

    /*
     * Driver: hotspot sut/lib/poparser.js
     * Proves: a duplicate msgid with validation on throws
     * Oracle: char-api-1
     * Kind: characterization
     */
    it.only('throws on a duplicate when validation is on', () => {
      assert.throws(() => gettextParser.po.parse(po, { validation: true }), /Duplicate msgid/);
    });
  });
});
JS
  commit po
  po_pick
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"ok: 2 new tests carry provenance and an assertion"* ]]
  [[ $output == *"char: harness/component/po-duplicate-msgid-test.js:29 throws on a duplicate when validation is on: Driver hotspot sut/lib/poparser.js"* ]]
}

@test "check: JS and TS test files named in each common style are read" {
  mkdir -p "$R/harness/unit"
  for f in a-test.js b.test.mjs c.spec.ts d_test.cjs e-spec.tsx f_spec.js g.test.cts test-h.js; do
    printf "test('no block in %s', () => {\n  assert.ok(true);\n});\n" "$f" > "$R/harness/unit/$f"
  done
  commit names
  chk
  [ "$status" -eq 1 ]
  for f in a-test.js b.test.mjs c.spec.ts d_test.cjs e-spec.tsx f_spec.js g.test.cts test-h.js; do
    [[ $output == *"provenance: harness/unit/$f:1 no block in $f: no Driver line"* ]]
  done
}

@test "check: the assertion floor sees node:assert calls, its named imports, t.assert and expect" {
  mkdir -p "$R/harness/unit"
  block() { printf '  // Driver: stake 1\n  // Proves: x\n  // Oracle: doc-3\n  // Kind: spec\n'; }
  {
    printf "import { test } from 'node:test';\nimport { strictEqual, rejects as rej } from 'node:assert/strict';\nconst { deepEqual } = require('assert');\n\n"
    for body in "assert.deepStrictEqual(f(), [1]);" "assert.doesNotThrow(() => f());" "assert.throws(() => f(), TypeError);" \
      "await assert.rejects(g());" "strictEqual(f(), 1);" "await rej(g());" "deepEqual(f(), [1]);" "t.assert.ok(f());" \
      "expect(f()).toBe(1);" "f();"; do
      block
      printf "test('runs %s', async (t) => {\n  %s\n});\n\n" "${body%%(*}" "$body"
    done
    block
    printf "it('runs on one line', () => expect(f()).toBe(1));\n"
  } > "$R/harness/unit/floor.test.js"
  commit floor
  chk
  [ "$status" -eq 1 ]
  [ "$(grep -c '^assertion:' <<<"$output")" -eq 1 ]
  [[ $output == *"assertion: harness/unit/floor.test.js:"*" runs f: no assertion"* ]]
}

@test "check: a /* */ block with bare lines, or */ on its last field, reads" {
  mkdir -p "$R/harness/unit"
  cat > "$R/harness/unit/range.spec.ts" <<'TS'
describe("range", () => {
  /*
    Driver: stake 1
    Proves: a nested range keeps the outer end
    Oracle: doc-3
    Kind: spec
  */
  test("nested range", () => {
    expect(normalize([[0, 10], [2, 3]])).toEqual([[0, 10]]);
  });

  /** Driver: stake 2
   *  Proves: an empty list stays empty
   *  Oracle: doc-3
   *  Kind: spec */
  it("empty", () => {
    expect(normalize([])).toEqual([]);
  });
});
TS
  commit blocks
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"ok: 2 new tests"* ]]
}

@test "check: a test name holding the other quote mark reads whole" {
  mkdir -p "$R/harness/unit"
  cat > "$R/harness/unit/quote.test.js" <<'JS'
// Driver: stake 1
// Proves: x
// Oracle: doc-3
// Kind: spec
it("doesn't drop the header", () => {
  expect(f()).toBe(1);
});

it("doesn't keep the footer", () => {
  expect(f()).toBe(2);
});
JS
  commit quote
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"provenance: harness/unit/quote.test.js:9 doesn't keep the footer: no Driver line"* ]]
  ! grep -qE "^(provenance|assertion): .*doesn't drop the header:" <<<"$output"
}

@test "check: a JS file a layer's run names by a glob such as *.check.mjs is a test file" {
  mkdir -p "$R/harness/unit"
  printf "test('no block', () => {\n  assert.ok(true);\n});\n" > "$R/harness/unit/parse.check.mjs"
  printf "export const po = 1;\n" > "$R/harness/unit/fixtures.mjs"
  printf '#!/usr/bin/env bash\nexec node --test --test-reporter=junit "**/*.check.mjs"\n' > "$R/harness/unit/run"
  commit glob
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"provenance: harness/unit/parse.check.mjs:1 no block: no Driver line"* ]]
  [[ $output != *fixtures.mjs* ]]
}

@test "new: prints file and name for each test the branch adds" {
  mkdir -p "$R/harness/component"
  printf "it('keeps the last', () => {\n  assert.ok(1);\n});\n" > "$R/harness/component/po-test.js"
  commit po
  run python3 "$P" new --repo "$R" --branch "$BR"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'harness/component/po-test.js\tkeeps the last')" ]
}
