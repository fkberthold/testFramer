#!/usr/bin/env bats
# current-check.sh finds a claim about what the code does today that no run
# backs (testFramer-own.119). In run 7 intent-char-1's brief said an empty
# chat was absent by default. The code kept it in result.json either way,
# and the gate found it at T+40.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  CC="$REPO/skills/framer-recon/current-check.sh"
  T="$BATS_TEST_TMPDIR"
}

brief() { # brief <key> <If line> <Evidence line>
  cat <<EOB

## $1
Kind: intent
Q: Does an empty chat show up in the export?
Options: current, keep, ask
$2
If keep: tests assert it shows. A user sees it. Risk: low.
If ask: no test asserts either. A user sees no change. Risk: untested.
$3
Rec: current [claude]
Pick:
EOB
}

@test "a current option with no run and no tag is named" {
  { echo '## Briefs'; brief intent-char-1 'If current: tests assert an empty chat is absent. A user sees no file. Risk: low.' 'Evidence: sut/android_handler.py:1217'; } > "$T/docs.md"
  run bash "$CC" "$T/docs.md"
  [ "$status" -eq 1 ]
  [[ $output == *"$T/docs.md: intent-char-1: If current: says what the code does today"* ]]
}

@test "a run quoted on Evidence passes" {
  brief intent-char-1 'If current: tests assert the chat is in result.json. A user sees it there. Risk: low.' 'Evidence: ran `wtsexporter -a -j out.json`: "1 chat written" (.framer/logs/docs/char-1.log)' > "$T/docs.md"
  run bash "$CC" "$T/docs.md"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "an option tagged [claude] unverified passes" {
  brief intent-char-1 'If current: tests assert it is absent. A user sees no file. Risk: low. [claude] unverified' 'Evidence: no fixture in 2 min' > "$T/docs.md"
  run bash "$CC" "$T/docs.md"
  [ "$status" -eq 0 ]
}

@test "a conflict's code option needs the same backing" {
  brief intent-doc-4 'If code: tests assert -a -i runs. A user sees both read. Risk: locks the bug in.' 'Evidence: sut/__main__.py:312' > "$T/picks.md"
  brief intent-doc-5 'If code: tests assert it. A user sees it. Risk: x.' 'Evidence: ran `pk -a -i`: "exit 0"' >> "$T/picks.md"
  run bash "$CC" "$T/picks.md"
  [ "$status" -eq 1 ]
  [[ $output == *"intent-doc-4: If code:"* ]]
  [[ $output != *"intent-doc-5"* ]]
}

@test "a char entry needs a Ran: line or an unverified tag on its Claim" {
  cat > "$T/expectations.md" <<'EOE'
# Expectations

### char-1 (rank 4) [claude]
Claim: an empty chat is absent from the export.
Source: sut/android_handler.py:1217
Confidence: none, searched README and help

### char-2 (rank 4) [claude]
Claim: an empty chat stays in result.json.
Source: sut/android_handler.py:1217
Ran: `python -c "..."` printed "{'1': {'messages': {}}}" (.framer/logs/docs/char-2.log)
Confidence: none, searched README

### char-3 (rank 4) [claude]
Claim: a bad key exits 1. [claude] unverified
Source: sut/x.py:3
Confidence: none

### doc-1 (rank 2) [claude]
Claim: the help says one device type.
Source: sut/__main__.py:313
Confidence: medium
EOE
  run bash "$CC" "$T/expectations.md"
  [ "$status" -eq 1 ]
  [ "$output" = "$T/expectations.md: char-1: Claim says what the code does today, with no Ran: line and no [claude] unverified" ]
}

@test "no file is a usage error" {
  run bash "$CC"
  [ "$status" -eq 2 ]
}

@test "the docs lane runs the check and says how to back a current claim" {
  a=$REPO/agents/framer-docs.md
  grep -q 'framer-recon/current-check.sh' "$a"
  grep -q 'Evidence: ran `<command>`: "<output>"' "$a"
  grep -q '^Ran: `<command>` printed "<output>"' "$a"
  grep -q '\[claude\] unverified' "$a"
  grep -q '.framer/logs/docs/' "$a"
  grep -q 'current-check.sh' "$REPO/skills/framer-recon/SKILL.md"
}
