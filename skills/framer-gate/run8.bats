#!/usr/bin/env bats
# Run 8's gate stops, replayed through provenance.py and route.sh
# (testFramer-own.140, .139). The test files, entries and picks are run 8's
# own, trimmed. Four stops were false and come out backed: a conftest.py
# read as a test file, a code-pick test held to the doc it overrides, a
# fixture-manifest oracle and an argparse exit 2. The true stops stay:
# strict xfail, characterization in a risk module, a value only the code
# names. A test that only pins wording copied from the code is sent back.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  P="$BATS_TEST_DIRNAME/provenance.py"
  RT="$BATS_TEST_DIRNAME/route.sh"
  R="$BATS_TEST_TMPDIR/root"
  S=sut/Whatsapp_Chat_Exporter
  git init -q -b main "$R"
  mkdir -p "$R/$S" "$R/harness/component" "$R/harness/unit" "$R/harness/e2e" \
    "$R/harness/support/invoke" "$R/harness/support/android_fixture" "$R/.framer/recon"
  cat > "$R/$S/__main__.py" <<'PY'
from argparse import ArgumentParser


def setup_argument_parser() -> ArgumentParser:
    """Set up and return the argument parser with all options."""
    parser = ArgumentParser(
        description='A customizable Android and iOS/iPadOS WhatsApp database parser that '
        'will give you the history of your WhatsApp conversations in HTML '
        'and JSON. Android Backup Crypt12, Crypt14 and Crypt15 supported.',
        epilog=f'WhatsApp Chat Exporter: {__version__} Licensed with MIT. See '
        'https://wts.knugi.dev/docs?dest=osl for all open source licenses.'
    )
    device_group = parser.add_argument_group('Device Type')
    device_group.add_argument(
        '-a', '--android', dest='android', default=False, action='store_true',
        help="Define the target as Android"
    )
    device_group.add_argument(
        '-i', '--ios', dest='ios', default=False, action='store_true',
        help="Define the target as iPhone/iPad"
    )
    input_group = parser.add_argument_group('Input Files')
    input_group.add_argument(
        "-w", "--wa", dest="wa", default=None,
        help="Path to contact database (default: wa.db/ContactsV2.sqlite)"
    )
    return parser


def validate_args(parser, args):
    if args.headline and "??" not in args.headline:
        parser.error("--headline must contain '??' for replacement.")
    if args.size is not None:
        try:
            args.size = readable_to_bytes(args.size)
        except ValueError:
            parser.error(
                "The value for --split must be pure bytes or use a proper unit (e.g., 1048576 or 1MB)"
            )
PY
  cat > "$R/$S/utility.py" <<'PY'
def readable_to_bytes(size_str: str) -> int:
    """Convert human-readable size string to bytes.

    Args:
        size_str: Size string (e.g., "1MB", "2.5 KB", "512")

    Raises:
        ValueError: If the input string is invalid.
    """
    return 0


def get_file_name(contact, chat):
    """Generates a sanitized filename and contact name for a chat.

    Raises:
        ValueError: If the contact format is unexpected.
    """
    if "@" not in contact:
        raise ValueError("Unexpected contact format: " + contact)
    return contact.split("@")[0], chat.name


def safe_name(text: str) -> str:
    """Sanitize a string for use as a file name.

    Returns:
        str: The sanitized string with only alphanumerics, underscores, or hyphens.
    """
    return "-".join("".join(c for c in text if c.isalnum() or c in "-_ .").split())
PY
  cat > "$R/$S/android_handler.py" <<'PY'
import logging


def contacts(db, data, enrich_from_vcards):
    if not db.execute("SELECT count() FROM wa_contacts").fetchone()[0]:
        if enrich_from_vcards:
            logging.info(
                "No contacts profiles found in the default database, contacts will be imported from the specified vCard file.")
        else:
            logging.warning(
                "No contacts profiles found in the default database, consider using --enrich-from-vcards for adopting names from exported contacts from Google")
        return False
PY
  # Run 8's component run script. Its comments name conftest.py and test_*.py.
  cat > "$R/harness/component/run" <<'SH'
#!/usr/bin/env bash
# component layer
# Tool: pytest, from the shared venv at $FRAMER_ROOT/.venv
# Tests go in: harness/component/
# File names: test_*.py, copy test_pattern.py
# Setup comes from: the cli fixture of harness/support/invoke, loaded by conftest.py
set -euo pipefail
"$FRAMER_ROOT/.venv/bin/python" -m pytest -q -p no:cacheprovider "$HARNESS_DIR/$HARNESS_LAYER"
SH
  cat > "$R/harness/support/invoke/invoke.py" <<'PY'
import pytest


@pytest.fixture
def cli(tmp_path):
    return lambda args, inputs=(): None
PY
  cat > "$R/harness/support/android_fixture/build.py" <<'PY'
def build_android(path, chats=None, contacts=True):
    """Write msgstore.db and wa.db, and return their paths with a manifest of every row."""
    return {"msgstore": path / "msgstore.db", "wa": path / "wa.db", "manifest": {"messages": []}}
PY
  : > "$R/.framer/stakes.md"
  printf 'STATUS: done\nRISK: %s/android_handler.py, %s/utility.py, %s/__main__.py\n---\n' "$S" "$S" "$S" > "$R/.framer/recon/stakes.md"
  m=$(grep -n 'pure bytes' "$R/$S/__main__.py" | cut -d: -f1)
  h=$(grep -n "must contain '??'" "$R/$S/__main__.py" | cut -d: -f1)
  w=$(grep -n 'consider using' "$R/$S/android_handler.py" | cut -d: -f1)
  cat > "$R/.framer/expectations.md" <<MD
# Expectations

### doc-2 (rank 2) [claude]
Claim: an invalid size raises ValueError, and on the CLI \`--split\` with a bad value stops with "The value for --split must be pure bytes or use a proper unit (e.g., 1048576 or 1MB)".
Source: docstring $S/utility.py:8
Message: $S/__main__.py:$m stderr "The value for --split must be pure bytes or use a proper unit (e.g., 1048576 or 1MB)"
Layer: unit

### doc-3 (rank 2) [claude]
Claim: safe_name returns a string with only alphanumerics, underscores or hyphens.
Source: docstring $S/utility.py:28
Conflict: $S/utility.py:30 keeps "." too, so safe_name("a.b c/d!") returns 'a.b-cd' [claude]

### doc-6 (rank 2) [claude]
Claim: an Android export whose contact database has no contacts warns the user to consider --enrich-from-vcards, and with --enrich-from-vcards set it logs an info line instead.
Source: sut/README.md:51-55
Message: $S/android_handler.py:$w logging warning "No contacts profiles found in the default database, consider using --enrich-from-vcards for adopting names from exported contacts from Google"
Layer: component

### doc-7 (rank 2) [claude]
Claim: --headline without the '??' placeholder stops with "--headline must contain '??' for replacement.", and '??' is replaced by the chat name.
Source: sut/README.md:221-222
Message: $S/__main__.py:$h stderr "--headline must contain '??' for replacement."

### doc-9 (rank 2) [claude]
Claim: get_file_name raises ValueError "Unexpected contact format" for a contact with no "@" (other than the three special IDs), and replaces "/" and "\\" in the chat name with "-".
Source: docstring $S/utility.py:13-18

### doc-11 (rank 2) [claude]
Claim: a bad --split value is refused.
Source: sut/README.md:90

### char-2 (rank 4) [claude]
Claim: $S/__main__.py:8 \`'will give you the history of your WhatsApp conversations in HTML '\` keeps its current outcome. [claude] unverified
Source: $S/__main__.py:8

### char-6 (rank 4) [claude]
Claim: $S/__main__.py:13 \`device_group = parser.add_argument_group('Device Type')\` keeps its current outcome. [claude] unverified
Source: $S/__main__.py:13

### char-component-media-move-1 (rank 4) [claude]
Claim: with -c, wtsexporter moves the folder given by -m under the output dir, out/<media>, and the source folder no longer exists.
Source: $S/__main__.py:596-617
MD
  cat > "$R/.framer/picks.md" <<'MD'
# Picks

## intent-doc-2
Kind: intent
Q: When a user passes --split 1.5, should the tool stop with its clear message, or is the crash acceptable?
Options: doc, code, ask
If doc: tests assert readable_to_bytes("1.5") raises ValueError (or returns 1). A user sees the friendly --split message. Risk: the test fails today.
If code: tests assert readable_to_bytes("1.5") raises KeyError, which is what it does today. A user sees a traceback. Risk: locks in a crash.
Evidence: ran readable_to_bytes on '1.5' in an isolated exec: "'1.5' raises KeyError ''" (.framer/logs/docs/utility-run.log)
Pick: doc [frank]

## intent-doc-3
Kind: intent
Q: Should a dot in a chat name be stripped, as the comment says, or kept, as the code does?
Options: doc, code, ask
If doc: tests assert safe_name("a.b") has no ".". A user gets names with no dots. Risk: the test fails today.
If code: tests assert safe_name("a.b c/d!") == 'a.b-cd', which is what it returns today. A user sees dots kept. Risk: a name ending in "." can break on FAT drives.
Evidence: ran safe_name in an isolated exec: "safe_name(\"a.b c/d!\") -> 'a.b-cd'" (.framer/logs/docs/utility-run.log)
Pick: code [frank]
MD
  git -C "$R" add -A && git -C "$R" commit -qm base
}

# Put a file on a new branch bead/$1, from stdin, at path $2.
on_branch() {
  git -C "$R" checkout -q -b "bead/$1" main
  mkdir -p "$(dirname "$R/$2")"
  cat > "$R/$2"
  git -C "$R" add -A && git -C "$R" commit -qm "$1"
  git -C "$R" checkout -q main
}
chk() { run python3 "$P" check --repo "$R" --branch "bead/$1" --framer "$R/.framer"; }

@test "run 8 component-runner: a conftest.py that only imports a fixture isn't a test file" {
  on_branch component-runner harness/component/conftest.py <<'PY'
"""Component tests run the wtsexporter CLI as a child, one temp dir per call."""
from invoke import cli  # noqa: F401
PY
  chk component-runner
  [ "$status" -eq 0 ]
  [[ $output != *"skip:"* ]]
  [[ $output == *"ok: 0 new tests"* ]]
}

@test "a helper module that a run script's comment glob covers isn't a test file" {
  on_branch helpers harness/component/fixtures_data.py <<'PY'
def chat(name):
    return {"name": name}
PY
  chk helpers
  [ "$status" -eq 0 ]
  [[ $output != *"skip:"* ]]
}

@test "a file a run script names by its own line is still a test file" {
  git -C "$R" checkout -q -b bead/named main
  printf '#!/usr/bin/env bash\npython3 -m pytest checks.py\n' > "$R/harness/component/run"
  printf 'def helper():\n    return 1\n' > "$R/harness/component/checks.py"
  git -C "$R" add -A && git -C "$R" commit -qm named && git -C "$R" checkout -q main
  chk named
  [[ $output == *"skip: harness/component/checks.py: a test file with no test it can read"* ]]
}

@test "run 8 safe-name: a code-pick test is backed by its pick's If and Evidence lines" {
  on_branch safe-name harness/unit/test_safe_name.py <<'PY'
from Whatsapp_Chat_Exporter.utility import safe_name


def test_safe_name_keeps_dots_joins_words_with_hyphen():
    """safe_name keeps dots, turns spaces into one hyphen and drops other symbols.

    Driver: pick intent-doc-3, doc-3
    Proves: safe_name('a.b c/d!') == 'a.b-cd', so a dot in a chat name stays in the file name
    Oracle: doc-3, docstring sut/Whatsapp_Chat_Exporter/utility.py:28
    Kind: spec
    """
    result = safe_name("a.b c/d!")
    assert result == "a.b-cd"
    assert all(c.isalnum() or c in "-_." for c in result)
PY
  chk safe-name
  [ "$status" -eq 0 ]
  [[ $output == *"backed: harness/unit/test_safe_name.py:4 test_safe_name_keeps_dots_joins_words_with_hyphen: pick intent-doc-3 (code) names a.b-cd"* ]]
}

@test "run 8 e2e: values drawn from a merged fixture capability's manifest are backed" {
  on_branch e2e harness/e2e/test_android_export.py <<'PY'
"""E2E: wtsexporter -a on the synthetic Android fixture databases."""
import json

from build import build_android
from invoke import cli  # noqa: F401, pytest finds the fixture by name


def _export(cli, tmp_path, contacts=True):
    built = build_android(tmp_path / "in", contacts=contacts)
    r = cli(["-a", "-d", "msgstore.db", "-w", "wa.db", "-o", "out", "-j", "out.json"],
            inputs=[built["msgstore"], built["wa"]])
    return built["manifest"], r


def test_android_export_writes_every_message(cli, tmp_path):
    """Every fixture message reaches the JSON with sender, time and reply link.

    Driver: hotspot sut/Whatsapp_Chat_Exporter/android_handler.py, doc-6
    Proves: all 5 fixture messages appear in out.json with from_me, timestamp and reply key
    Oracle: doc-6
    Kind: spec
    """
    man, r = _export(cli, tmp_path)
    assert r.code == 0, r.stderr
    out = json.loads((r.dir / "out.json").read_text())
    for m in man["messages"]:
        got = out[m["chat_jid"]]["messages"][str(m["_id"])]
        assert got["key_id"] == m["key_id"]
        assert got["reply"] == m["reply_to"], f"reply link lost on {m['key_id']}"
PY
  chk e2e
  [ "$status" -eq 0 ]
  [[ $output == *"backed: harness/e2e/test_android_export.py:15 test_android_export_writes_every_message: values come from harness/support/android_fixture/build.py, a merged capability's data"* ]]
}

@test "a test with no literal value and no merged fixture is still unclear" {
  on_branch bare harness/component/test_bare.py <<'PY'
def test_runs(cli):
    """Driver: doc-6
    Proves: the run exits as before
    Oracle: doc-6
    Kind: spec
    """
    r = cli(["-a"])
    assert r.code == r.code
PY
  chk bare
  [[ $output == *"unclear: harness/component/test_bare.py:1 test_runs: the assertions hold no value to compare with doc-6"* ]]
}

@test "a fixture builder added on the same branch doesn't back the test" {
  git -C "$R" checkout -q -b bead/same main
  printf 'def make_db(p):\n    return {"manifest": {}}\n' > "$R/harness/support/android_fixture/mk.py"
  cat > "$R/harness/e2e/test_same.py" <<'PY'
from mk import make_db


def test_rows(tmp_path):
    """Driver: doc-6
    Proves: rows come back
    Oracle: doc-6
    Kind: spec
    """
    man = make_db(tmp_path)
    assert man["manifest"] == man["manifest"]
PY
  git -C "$R" add -A && git -C "$R" commit -qm same && git -C "$R" checkout -q main
  chk same
  [[ $output == *"unclear: harness/e2e/test_same.py:4 test_rows"* ]]
}

@test "run 8 split-size: a module constant message and argparse's exit 2 are backed, the strict xfail still pins" {
  on_branch split-size harness/component/test_split_size.py <<'PY'
"""--split with a bad size stops with the documented friendly message."""
import pytest

MSG = ("The value for --split must be pure bytes or use a proper unit "
       "(e.g., 1048576 or 1MB)")


def test_split_bad_unit_gets_friendly_message(cli):
    """--split 100X is refused with the doc-2 message.

    Driver: pick intent-doc-2, doc-2
    Proves: --split 100X exits 2 with the doc-2 message on stderr
    Oracle: doc-2
    Kind: spec
    """
    r = cli(["-a", "--split", "100X"])
    assert r.code == 2
    assert MSG in r.stderr
    assert "error:" in r.stderr


@pytest.mark.xfail(strict=True, reason="doc-2 real bug: unitless decimal raises KeyError")
def test_split_unitless_decimal_gets_friendly_message(cli):
    """--split 1.5 is refused with the doc-2 message, not a traceback.

    Driver: pick intent-doc-2, doc-2
    Proves: --split 1.5 exits 2 with the doc-2 message on stderr
    Oracle: doc-2
    Kind: spec
    """
    r = cli(["-a", "--split", "1.5"])
    assert r.code == 2
    assert MSG in r.stderr
    assert "Traceback" not in r.stderr
PY
  chk split-size
  [ "$status" -eq 0 ]
  [[ $output == *"backed: harness/component/test_split_size.py:8 test_split_bad_unit_gets_friendly_message: doc-2 names"* ]]
  [[ $output != *"unbacked:"* ]]
  [[ $output == *"xfail: harness/component/test_split_size.py:23 test_split_unitless_decimal_gets_friendly_message: strict expected failure"* ]]
}

@test "exit 2 and error: alone are backed by an entry whose Message is a parser.error" {
  on_branch exit2 harness/component/test_exit2.py <<'PY'
def test_headline_refused(cli):
    """Driver: doc-7
    Proves: a bad headline exits 2 with an argparse error
    Oracle: doc-7
    Kind: spec
    """
    r = cli(["-a", "--headline", "x"])
    assert r.code == 2
    assert "error:" in r.stderr
PY
  chk exit2
  [[ $output == *"backed: harness/component/test_exit2.py:1 test_headline_refused: doc-7 names 2, error: (parser.error at sut/Whatsapp_Chat_Exporter/__main__.py:"* ]]
}

@test "exit 2 against an entry with no parser.error Message stays unclear" {
  on_branch exit2b harness/component/test_exit2b.py <<'PY'
def test_split_refused(cli):
    """Driver: doc-11
    Proves: a bad split value exits 2
    Oracle: doc-11
    Kind: spec
    """
    r = cli(["-a", "--split", "x"])
    assert r.code == 2
    assert "error:" in r.stderr
PY
  chk exit2b
  [[ $output == *"unclear: harness/component/test_exit2b.py:1 test_split_refused: doc-11 names no value"* ]]
}

@test "run 8 empty-contacts: a [WARNING] level is backed by a logging warning Message" {
  on_branch empty-contacts harness/component/test_empty_contacts.py <<'PY'
"""Component tests for the empty contact database warning, doc-6."""
from build import build_android

WARNING = ("No contacts profiles found in the default database, consider using "
           "--enrich-from-vcards for adopting names from exported contacts from Google")


def test_empty_contacts_warns_then_vcards_silence_it(cli, tmp_path):
    """An empty wa.db warns about --enrich-from-vcards.

    Driver: doc-6, hotspot sut/Whatsapp_Chat_Exporter/android_handler.py
    Proves: an Android export with no contacts logs the doc-6 warning
    Oracle: doc-6
    Kind: spec
    """
    db = build_android(tmp_path / "in", contacts=False)
    r = cli(["-a", "-d", "msgstore.db", "-w", "wa.db"], inputs=[db["msgstore"], db["wa"]])
    assert r.code == 0, r.stderr
    line = next((l for l in r.stderr.splitlines() if WARNING in l), None)
    assert line is not None, r.stderr
    assert line.startswith("[WARNING]"), line
PY
  chk empty-contacts
  [ "$status" -eq 0 ]
  [[ $output == *"backed: harness/component/test_empty_contacts.py:8 test_empty_contacts_warns_then_vcards_silence_it: doc-6 names No contacts profiles found in the default database, consider using --enrich-from-vcards for adopting names from exported contacts from Google, [WARNING] (logging warning at sut/Whatsapp_Chat_Exporter/android_handler.py:"* ]]
}

@test "run 8 contact-format: a file name only the code's rule names stays unbacked" {
  on_branch contact-format harness/unit/test_contact_format.py <<'PY'
from Whatsapp_Chat_Exporter.utility import get_file_name


def test_slashes_in_chat_name_become_hyphens():
    """Slashes and backslashes in the chat name become hyphens in the file name.

    Driver: doc-9
    Proves: chat 'a/b\\c' for 123@s.whatsapp.net gives file name '123-a-b-c'
    Oracle: doc-9
    Kind: spec
    """
    file_name, name = get_file_name("123@s.whatsapp.net", Chat("a/b\\c"))
    assert file_name == "123-a-b-c"
    assert name == "a/b\\c"
PY
  chk contact-format
  [[ $output == *"unbacked: harness/unit/test_contact_format.py:4 test_slashes_in_chat_name_become_hyphens: asserts 123-a-b-c"* ]]
}

@test "run 8 survivor 9: help text copied from the code with no doc behind it pins wording" {
  on_branch surv-9 harness/component/test_survivor_main_setup_argument_parser_9.py <<'PY'
"""The --help description keeps its current wording."""


def test_help_description_names_html_history(cli):
    """--help prints the parser description with its HTML history phrase.

    Driver: survivor Whatsapp_Chat_Exporter.__main__.x_setup_argument_parser__mutmut_9
    Proves: --help exits 0 and its description reads "parser that will give you the history"
    Oracle: char-2
    Kind: characterization
    """
    r = cli(["--help"])
    assert r.code == 0
    text = " ".join(r.stdout.split())
    assert ("database parser that will give you the history of your "
            "WhatsApp conversations in HTML and JSON.") in text
PY
  chk surv-9
  [ "$status" -eq 1 ]
  [[ $output == *"wording: harness/component/test_survivor_main_setup_argument_parser_9.py:4 test_help_description_names_html_history: pins wording"* ]]
}

@test "run 8 survivor 38: a group title and flag names copied from the code pin wording" {
  on_branch surv-38 harness/component/test_survivor_main_setup_argument_parser_38.py <<'PY'
def test_help_lists_device_type_group(cli):
    """--help shows a Device Type section that holds the device flags.

    Driver: survivor Whatsapp_Chat_Exporter.__main__.x_setup_argument_parser__mutmut_38
    Proves: --help prints a "Device Type:" heading, and --android and --ios come after it
    Oracle: char-6
    Kind: characterization
    """
    r = cli(["--help"])
    assert r.code == 0
    assert "\nDevice Type:\n" in r.stdout
    section = r.stdout.split("\nDevice Type:\n", 1)[1]
    assert "--android" in section
    assert "--ios" in section
PY
  chk surv-38
  [ "$status" -eq 1 ]
  [[ $output == *"wording: harness/component/test_survivor_main_setup_argument_parser_38.py:1 test_help_lists_device_type_group: pins wording"* ]]
}

@test "a key or flag name copied from the code, with no phrase, doesn't pin wording" {
  on_branch keys harness/component/test_keys.py <<'PY'
def test_help_lists_android(cli):
    """Driver: hotspot sut/Whatsapp_Chat_Exporter/__main__.py
    Proves: --help lists the android flag
    Oracle: char-6
    Kind: characterization
    """
    r = cli(["--help"])
    assert "--android" in r.stdout
PY
  chk keys
  [ "$status" -eq 0 ]
  [[ $output != *"wording:"* ]]
}

@test "a doc-backed message copied from the code doesn't pin wording" {
  on_branch arg-rules harness/component/test_arg_rules.py <<'PY'
def test_headline_without_placeholder_is_refused(cli):
    """Driver: doc-7
    Proves: --headline lacking '??' exits 2 with the doc-7 message on stderr
    Oracle: doc-7
    Kind: spec
    """
    r = cli(["-a", "--headline", "My chat"])
    assert r.code == 2
    assert "--headline must contain '??' for replacement." in r.stderr
    assert "error:" in r.stderr
PY
  chk arg-rules
  [ "$status" -eq 0 ]
  [[ $output != *"wording:"* ]]
  [[ $output == *"backed: harness/component/test_arg_rules.py:1"* ]]
}

@test "run 8 media-move: a characterization test with no literal stays a char line, no wording" {
  on_branch media-move harness/component/test_media_move.py <<'PY'
from build import build_android


def test_move_media_puts_media_in_output(cli, tmp_path):
    """With -c the media folder moves under the output dir and nothing is lost.

    Driver: hotspot sut/Whatsapp_Chat_Exporter/__main__.py, hole sut/Whatsapp_Chat_Exporter/__main__.py:596-617
    Proves: -a -c -m WhatsApp moves every media file byte for byte to out/WhatsApp
    Oracle: char-component-media-move-1
    Kind: characterization
    """
    built = build_android(tmp_path / "WhatsApp")
    r = cli(["-a", "-m", "WhatsApp", "-o", "out", "-c"], inputs=[built["msgstore"]])
    assert r.code == 0, r.stderr
    assert not (r.dir / "WhatsApp").exists(), "source media folder still there after -c"
PY
  chk media-move
  [ "$status" -eq 0 ]
  [[ $output != *"wording:"* ]]
  [[ $output == *"char: harness/component/test_media_move.py:4 test_move_media_puts_media_in_output: Driver hotspot"* ]]
}

# route.sh on check-tests' real output, with run 8's bead for each.
route_of() {
  local id=$1 desc=$2 labels=${3:-test}
  python3 "$P" check --repo "$R" --branch "bead/$id" --framer "$R/.framer" > "$BATS_TEST_TMPDIR/$id.tests"
  printf 'lines: 20, budget 120\nok: brief matches the red run\n' > "$BATS_TEST_TMPDIR/brief"
  : > "$BATS_TEST_TMPDIR/outside"
  jq -n --arg d "$desc" --arg l "$labels" '[{id: "x", labels: ($l | split(",")), description: $d, notes: ""}]' > "$BATS_TEST_TMPDIR/bead"
  run bash "$RT" --bead "$BATS_TEST_TMPDIR/bead" --tests "$BATS_TEST_TMPDIR/$id.tests" --brief "$BATS_TEST_TMPDIR/brief" \
    --outside "$BATS_TEST_TMPDIR/outside" --stakes "$R/.framer/recon/stakes.md"
}

@test "route: run 8 safe-name and split-size replay, one auto and one held for its strict xfail" {
  on_branch safe-name harness/unit/test_safe_name.py <<'PY'
def test_safe_name_keeps_dots():
    """Driver: pick intent-doc-3, doc-3
    Proves: safe_name keeps the dot
    Oracle: doc-3
    Kind: spec
    """
    assert safe_name("a.b c/d!") == "a.b-cd"
PY
  route_of safe-name $'Oracle: doc-3\nFiles: harness/unit/test_safe_name.py'
  [ "$status" -eq 0 ]
  [ "$output" = "route: auto" ]
  on_branch device harness/component/test_device_check.py <<'PY'
import pytest


@pytest.mark.xfail(strict=True, reason="doc-7 real bug: never fires")
def test_refused(cli):
    """Driver: doc-7
    Proves: refused
    Oracle: doc-7
    Kind: spec
    """
    r = cli(["-a"])
    assert "--headline must contain '??' for replacement." in r.stderr
PY
  route_of device $'Oracle: doc-7\nFiles: harness/component/test_device_check.py'
  [ "$status" -eq 1 ]
  [[ $output == *"stop: strict expected failure, pins a real bug: harness/component/test_device_check.py:5 test_refused"* ]]
}
