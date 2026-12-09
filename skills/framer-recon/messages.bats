#!/usr/bin/env bats
# A message the code shows a user is an expectation when a doc backs it
# (testFramer-own.126). In run 7 android_handler warned "consider using
# --enrich-from-vcards" with an empty contacts table. README:51-55 says so,
# no test checked it, and a mutant that swapped the warning for an info line
# survived.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  CC="$REPO/skills/framer-recon/current-check.sh"
  T="$BATS_TEST_TMPDIR"
}

holds() {
  grep -qiE "$2" "$REPO/$1" && return 0
  tr '\n' ' ' < "$REPO/$1" | tr -s ' ' | grep -qiE "$2" || { echo "$1 lacks: $2"; return 1; }
}

entry() { # entry <id> <Source line> <Message line>
  cat <<EOE

### $1 (rank 2) [claude]
Claim: with -skip-bad, colsum says on stderr how many values it skipped.
$2
$3
Layer: e2e
Area: sut/main.go
Confidence: medium, the README states it
EOE
}

@test "a message entry citing a doc and the code line passes" {
  entry doc-8 'Source: sut/README.md:38-39' 'Message: sut/main.go:66 stderr "colsum: skipped values: %d"' > "$T/e.md"
  run bash "$CC" "$T/e.md"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a message whose only source is its own code is named" {
  entry doc-9 'Source: sut/main.go:66' 'Message: sut/main.go:66 stderr "colsum: skipped values: %d"' > "$T/e.md"
  run bash "$CC" "$T/e.md"
  [ "$status" -eq 1 ]
  [ "$output" = "$T/e.md: doc-9: Message: has no doc behind it, since Source: is the code that prints it" ]
}

@test "a message with no Source line, or no code line, is named" {
  { entry doc-10 '' 'Message: sut/main.go:66 stderr "skipped"'
    entry doc-11 'Source: sut/README.md:38' 'Message: stderr "skipped"'; } > "$T/e.md"
  run bash "$CC" "$T/e.md"
  [ "$status" -eq 1 ]
  [[ $output == *"doc-10: Message: has no doc behind it"* ]]
  [[ $output == *"doc-11: Message: names no path:line for the code that prints it"* ]]
}

# The gate's checks take a test whose oracle is a message entry, with caplog
# or capsys asserting the words.
@test "provenance.py passes caplog and capsys tests on a message oracle" {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t GIT_CONFIG_GLOBAL=/dev/null
  R="$T/root"
  git init -q -b main "$R"
  mkdir -p "$R/harness/component" "$R/.framer"
  echo 'Contacts come from wa.db' > "$R/.framer/stakes.md"
  entry doc-8 'Source: sut/README.md:51-55' 'Message: sut/android_handler.py:310 logging warning "consider using --enrich-from-vcards"' > "$R/.framer/expectations.md"
  git -C "$R" add -A && git -C "$R" commit -qm base
  git -C "$R" checkout -q -b bead/framer-msg
  cat > "$R/harness/component/test_contacts.py" <<'PY'
import logging


def test_empty_contacts_warns(caplog):
    """An empty contacts table tells the user about vCards.

    Driver: stake 1, doc-8
    Proves: no wa_contacts rows logs the --enrich-from-vcards advice
    Oracle: doc-8
    Kind: spec
    """
    with caplog.at_level(logging.WARNING):
        logging.getLogger("x").warning("consider using --enrich-from-vcards")
    assert any(r.levelno == logging.WARNING and "--enrich-from-vcards" in r.getMessage() for r in caplog.records)


def test_empty_contacts_stderr(capsys):
    """Driver: doc-8
    Proves: the advice reaches stderr
    Oracle: doc-8
    Kind: spec
    """
    import sys
    print("consider using --enrich-from-vcards", file=sys.stderr)
    assert "--enrich-from-vcards" in capsys.readouterr().err
PY
  git -C "$R" add -A && git -C "$R" commit -qm msg && git -C "$R" checkout -q main
  run python3 "$REPO/skills/framer-gate/provenance.py" check --repo "$R" --branch bead/framer-msg --framer "$R/.framer"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ ${lines[-1]} == ok:* ]]
  # The Message: line's words back both tests (testFramer-own.121).
  [[ $output == *"backed: harness/component/test_contacts.py:4 test_empty_contacts_warns: doc-8 names --enrich-from-vcards"* ]]
  [[ $output == *"backed: harness/component/test_contacts.py:17 test_empty_contacts_stderr: doc-8 names --enrich-from-vcards"* ]]
}

@test "the docs lane extracts documented messages, citing doc and code" {
  holds agents/framer-docs.md 'logging\.warning'
  holds agents/framer-docs.md 'print to stderr'
  holds agents/framer-docs.md '^Message: <path:line> <channel> "<text>"'
  holds agents/framer-docs.md 'A message with no doc behind it isn.t an expectation'
  holds agents/framer-docs.md 'enrich-from-vcards'
  grep -qF 'logger|log)\.(warning|warn|error|exception|critical)\(' "$REPO/agents/framer-docs.md"
  holds skills/framer-recon/SKILL.md 'A message row links the doc and the code line'
}

@test "the worker asserts a message its oracle names" {
  holds skills/framer-work/SKILL.md 'oracle entry has a `Message:` line'
  holds skills/framer-work/SKILL.md 'caplog'
  holds profiles/python.md 'caplog\.records'
  holds profiles/python.md 'capsys\.readouterr\(\)\.err'
  holds profiles/python.md 'capfd'
}

@test "the CLI fixture's answer key names the documented stderr message" {
  holds fixtures/ANSWERS-cli.md 'colsum: skipped values'
  holds fixtures/ANSWERS-cli.md 'README.md:38-39'
  holds fixtures/ANSWERS-cli.md 'main.go:66'
}
