#!/usr/bin/env bats
# Run 12's four false stops, replayed through provenance.py and route.sh
# (testFramer-y7l). The tests are run 12's own, trimmed. Three stopped as
# oracle unclear though each held a stated relation: a literal table times
# the input, parametrize rows, data from a merged support package. The e2e
# runner's pattern test kept Kind characterization on char-2 after Frank
# answered current, and stopped as a risk characterization.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  P="$BATS_TEST_DIRNAME/provenance.py"
  RT="$BATS_TEST_DIRNAME/route.sh"
  R="$BATS_TEST_TMPDIR/root"
  S=sut/Whatsapp_Chat_Exporter
  git init -q -b main "$R"
  mkdir -p "$R/$S" "$R/harness/support/android_db" "$R/.framer/recon"
  printf 'def readable_to_bytes(size_str):\n    return 0\n' > "$R/$S/utility.py"
  printf 'def main():\n    return 0\n' > "$R/$S/__main__.py"
  # The merged builder: a package, with no manifest.
  cat > "$R/harness/support/android_db/__init__.py" <<'PY'
def sample_chat():
    return None


def build_msgstore(path, chats):
    return path
PY
  printf 'STATUS: done\nRISK: %s/__main__.py\n---\n' "$S" > "$R/.framer/recon/stakes.md"
  : > "$R/.framer/stakes.md"
  cat > "$R/.framer/expectations.md" <<'MD'
# Expectations

### doc-9 (rank 2) [claude]
Claim: readable_to_bytes converts "1KB" to 1024 and "1MB" to 1048576, is case and space insensitive, and raises ValueError on an invalid string.
Source: sut/README.md:10

### doc-11 (rank 2) [claude]
Claim: --date is inclusive: "> D" keeps messages at or after D, "< D" at or before D, and "A - B" keeps A to B. A start after the end exits 2.
Source: sut/README.md:232

### char-2 (rank 4) [claude]
Claim: wtsexporter with no device flag stops with exit 1. [claude] unverified
Source: sut/Whatsapp_Chat_Exporter/__main__.py:1

### char-3 (rank 4) [claude]
Claim: an Android export of a 3 message chat writes every message text to the HTML and the JSON. [claude] unverified
Source: sut/Whatsapp_Chat_Exporter/__main__.py:1
MD
  cat > "$R/.framer/picks.md" <<'MD'
# Picks

## intent-char-2
Kind: intent
Q: With no device flag, should the run stop?
Options: current, char
Pick: current [frank]

## intent-char-3
Kind: intent
Q: Should every message's text land in both the HTML and the JSON?
Options: current, char
Pick: current [frank]
MD
  git -C "$R" add -A && git -C "$R" commit -qm base
}

on_branch() {
  git -C "$R" checkout -q -b "bead/$1" main
  mkdir -p "$(dirname "$R/$2")"
  cat > "$R/$2"
  git -C "$R" add -A && git -C "$R" commit -qm "$1"
  git -C "$R" checkout -q main
}
chk() { run python3 "$P" check --repo "$R" --branch "bead/$1" --framer "$R/.framer"; }

@test "run 12 size parsing: a literal table indexed by the input, times n, is backed by the numbers doc-9 names" {
  on_branch size harness/unit/test_size_parsing.py <<'PY'
from hypothesis import given, strategies as st

from Whatsapp_Chat_Exporter.utility import readable_to_bytes


@given(n=st.integers(min_value=0), unit=st.sampled_from(["KB", "MB"]))
def test_kb_mb_convert_by_1024(n, unit):
    """Driver: doc-9
    Proves: n KB is n*1024 and n MB is n*1048576
    Oracle: doc-9
    Kind: spec
    """
    assert readable_to_bytes(f"{n}{unit}") == n * {"KB": 1024, "MB": 1048576}[unit]
PY
  chk size
  [[ $output == *"backed: harness/unit/test_size_parsing.py:7 test_kb_mb_convert_by_1024: doc-9 names 1024, 1048576"* ]]
  [[ $output != *unclear:* ]]
}

@test "run 12 date filter: parametrize rows an assertion compares with are its values" {
  on_branch date harness/e2e/test_date_filter.py <<'PY'
import pytest


def _export(run_cli, date):
    msgs = [("before", 1), ("at", 2), ("after", 3)]
    return sorted(run_cli(["--date", date], msgs))


@pytest.mark.parametrize("date, kept", [
    ("> 2024-01-15 12:00", ["after", "at"]),
    ("< 2024-01-15 12:00", ["at", "before"]),
])
def test_date_filter_keeps_boundary_message(run_cli, date, kept):
    """Driver: doc-11
    Proves: "> D" keeps the messages at and after D, "< D" those at and before D
    Oracle: doc-11
    Kind: spec
    """
    assert _export(run_cli, date) == kept
PY
  chk date
  [[ $output == *"backed: harness/e2e/test_date_filter.py:13 test_date_filter_keeps_boundary_message: doc-11 names after, at, before"* ]]
  [[ $output != *unclear:* ]]
}

@test "run 12 android export: data from a merged support package backs the test" {
  on_branch export harness/e2e/test_android_export.py <<'PY'
from android_db import build_msgstore, sample_chat


def test_android_export_writes_every_message(run_cli, tmp_path):
    """Driver: pick intent-char-3
    Proves: every message text lands in the JSON
    Oracle: char-3
    Kind: spec
    """
    chat = sample_chat()
    db = build_msgstore(tmp_path / "msgstore.db", [chat])
    out = run_cli(["-a", "-d", db])
    assert [m["data"] for m in out] == [m.text for m in chat.messages]
PY
  chk export
  [[ $output == *"backed: harness/e2e/test_android_export.py:4 test_android_export_writes_every_message: values come from harness/support/android_db/__init__.py, a merged capability's data"* ]]
}

@test "run 12 e2e runner: a characterization test on char entries Frank answered current is settled, and doesn't stop" {
  on_branch runner harness/e2e/test_pattern.py <<'PY'
def test_no_device_flag_is_refused_characterization(run_cli):
    """Driver: hotspot sut/Whatsapp_Chat_Exporter/__main__.py
    Proves: no device flag exits 1
    Oracle: char-2
    Kind: characterization
    """
    assert run_cli([]).exit_code == 1
PY
  chk runner
  [[ $output == *"settled: harness/e2e/test_pattern.py:1 test_no_device_flag_is_refused_characterization: Kind characterization, but Frank answered intent-char-2 current, so the gate holds it as spec"* ]]
  [[ $output != *"char: "* ]]
  python3 "$P" check --repo "$R" --branch bead/runner --framer "$R/.framer" > "$BATS_TEST_TMPDIR/tests" || true
  printf 'lines: 20, budget 120\nok: brief matches the red run\n' > "$BATS_TEST_TMPDIR/brief"
  : > "$BATS_TEST_TMPDIR/outside"
  jq -n '[{id: "framer-cap-e2e-runner", labels: ["capability"], description: "Driver: hotspot sut/Whatsapp_Chat_Exporter/__main__.py\nFiles: harness/e2e/test_pattern.py", notes: ""}]' > "$BATS_TEST_TMPDIR/bead"
  run bash "$RT" --bead "$BATS_TEST_TMPDIR/bead" --tests "$BATS_TEST_TMPDIR/tests" --brief "$BATS_TEST_TMPDIR/brief" \
    --outside "$BATS_TEST_TMPDIR/outside" --stakes "$R/.framer/recon/stakes.md"
  [[ $output != *"characterization test in a high-risk area"* ]]
  [[ $output == *"intent-char-2 current"* ]]
  # A char-2 Frank answered char, or left open, still stops.
  sed -i 's/^Pick: current \[frank\]$/Pick: char [default]/' "$R/.framer/picks.md"
  chk runner
  [[ $output == *"char: harness/e2e/test_pattern.py:1 test_no_device_flag_is_refused_characterization"* ]]
}
