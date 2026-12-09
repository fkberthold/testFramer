#!/usr/bin/env bats
# Docstrings and signatures as an intent source, and contract-first tests
# (testFramer-own.124). A test written from a function's docstring guards
# against "works as coded". WhatsApp-Chat-Exporter documents 171 of its 191
# functions, all 32 in android_handler, and types fewer.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  DS="$REPO/skills/framer-recon/docstrings.py"
  P="$REPO/skills/framer-gate/provenance.py"
  CP="$REPO/skills/framer-plan/check-plan.sh"
  T="$BATS_TEST_TMPDIR"
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
}

holds() {
  grep -qiE "$2" "$REPO/$1" && return 0
  tr '\n' ' ' < "$REPO/$1" | tr -s ' ' | grep -qiE "$2" || { echo "$1 lacks: $2"; return 1; }
}

stats_py() {
  mkdir -p "$1/sut/tally"
  cat > "$1/sut/tally/stats.py" <<'PY'
"""Numbers about counted words."""


def shorten(word: str, limit: int = 10) -> str:
    """Cut a word to fit a report column.

    Args:
        word: the word to cut.
        limit: the widest the result may be, 10 by default.

    Returns:
        The word unchanged when it fits. A longer word is cut and ends
        with "...", and the result is never longer than limit.

    Raises:
        ValueError: when limit is less than 4.
    """
    if limit < 4:
        raise ValueError("limit must be at least 4")
    if len(word) <= limit:
        return word
    return word[:limit] + "..."


def tidy(word):
    """Tidy a word."""
    return word.strip()


def bare(n: int) -> int:
    return n
PY
}

# ---- docstrings.py: the docs lane's extractor ----

@test "docstrings.py lists each documented function with its signature, sections and specificity" {
  stats_py "$T"
  run python3 "$DS" "$T" sut/tally/stats.py
  [ "$status" -eq 0 ]
  [[ $output == *"sut/tally/stats.py:4 shorten(word: str, limit: int=10) -> str"* ]]
  [[ $output == *"  docstring: sut/tally/stats.py:5"* ]]
  [[ $output == *"  sections: Args, Returns, Raises"* ]]
  [[ $output == *'  values: 10, "...", 4'* ]]
  [[ $output == *"  specific: high"* ]]
  [[ $output == *"  typed: yes"* ]]
  [[ $output == *'  |     with "...", and the result is never longer than limit.'* ]]
  [[ $output == *"sut/tally/stats.py:25 tidy(word)"* ]]
  [[ $output == *"  specific: low"* ]]
  [[ $output == *"  typed: no"* ]]
  [[ $output == *"undocumented: sut/tally/stats.py:30 bare"* ]]
  [[ ${lines[-1]} == "functions 3, documented 2, typed 2" ]]
}

@test "docstrings.py walks a directory and names a file it can't read on a skip line" {
  stats_py "$T"
  echo 'package main' > "$T/sut/tally/main.go"
  run python3 "$DS" "$T" sut/tally
  [ "$status" -eq 0 ]
  [[ $output == *"shorten(word: str"* ]]
  [[ $output == *"skip: sut/tally/main.go: docstrings.py reads Python only"* ]]
  run python3 "$DS"
  [ "$status" -eq 2 ]
}

# ---- provenance.py: a docstring as the oracle ----

prov_repo() {
  R="$T/root"; BR=bead/framer-unit-shorten
  git init -q -b main "$R"
  mkdir -p "$R/harness/unit" "$R/.framer"
  stats_py "$R"
  printf '# Stakes\nReports never overflow a column\n' > "$R/.framer/stakes.md"
  printf '### doc-4\nClaim: a long word comes back cut, ending "...", never longer than the limit\nSource: docstring sut/tally/stats.py:5\n' > "$R/.framer/expectations.md"
  git -C "$R" add -A && git -C "$R" commit -qm base
  git -C "$R" checkout -q -b "$BR"
}
commit() { git -C "$R" add -A && git -C "$R" commit -qm "$1"; git -C "$R" checkout -q main; }
chk() { run python3 "$P" check --repo "$R" --branch "$BR" --framer "$R/.framer"; }

test_file() { # test_file <Oracle> <assert line>
  cat > "$R/harness/unit/test_stats.py" <<PY
from tally.stats import shorten


def test_long_word_fits():
    """A long word is cut to fit its column.

    Driver: stake 1
    Proves: a 20 letter word comes back no longer than 10 and ends "..."
    Oracle: $1
    Kind: spec
    """
    $2
PY
}

@test "check: a spec test whose Oracle is a docstring, asserting its values, is backed" {
  prov_repo
  test_file "docstring sut/tally/stats.py:5" 'assert len(shorten("internationalization")) <= 10'
  commit t
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"ok: 1 new tests"* ]]
  [[ $output == *"backed: harness/unit/test_stats.py:4 test_long_word_fits: docstring sut/tally/stats.py:5 names 10"* ]]
  [[ $output != *"cites no dict, doc or inv"* ]]
}

@test "check: the def line also finds the docstring, and a value it never names is unbacked" {
  prov_repo
  test_file "docstring sut/tally/stats.py:4" 'assert shorten("internationalization") == "internatio"'
  commit t
  chk
  [ "$status" -eq 0 ]
  [[ $output == *"unbacked: harness/unit/test_stats.py:4 test_long_word_fits: asserts internatio, which docstring sut/tally/stats.py:4 doesn't name"* ]]
}

@test "check: a docstring oracle that points at no docstring is a problem" {
  prov_repo
  test_file "docstring sut/tally/stats.py:21" 'assert shorten("ab") == "ab"'
  commit t
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"provenance: harness/unit/test_stats.py:4 test_long_word_fits: Oracle cites docstring sut/tally/stats.py:21, which holds no docstring there"* ]]
}

@test "check: a missing file, and a Go doc comment above the cited line" {
  prov_repo
  cat > "$R/sut/tally/fit.go" <<'GO'
package tally

// Fit cuts s to at most 10 runes and ends it with "...".
func Fit(s string) string { return s }
GO
  git -C "$R" add -A && git -C "$R" commit -qm go
  test_file "docstring sut/tally/fit.go:4, docstring sut/tally/gone.py:3" 'assert len(shorten("internationalization")) <= 10'
  commit t
  chk
  [ "$status" -eq 1 ]
  [[ $output == *"Oracle cites docstring sut/tally/gone.py:3, which holds no docstring there"* ]]
  [[ $output != *"fit.go:4, which holds no docstring"* ]]
}

# ---- check-plan.sh: a bead's Oracle may cite a docstring entry's docstring ----

@test "check-plan: Oracle may name the docstring an entry's Source cites, and it backs Kind spec" {
  printf '### doc-4\nClaim: never longer than the limit\nSource: docstring sut/tally/stats.py:5\nArea: sut/tally/stats.py\n' > "$T/exp.md"
  node() { # node <Oracle> <Kind>
    jq -n --arg o "$1" --arg k "$2" '{nodes: [{key: "u", id: "framer-unit-shorten", title: "shorten keeps to its column", type: "task", labels: ["test", "layer:unit"],
      description: "A long word must fit its report column, as the docstring of shorten states, or the report misaligns.\n\nDriver: doc-4\nOracle: \($o)\nKind: \($k)\nFiles: harness/unit/test_stats.py\nProof: sut/tally/stats.py:22 drop the cut"}], edges: []}'
  }
  # The graph lacks framer-run and the entry capability, so check-plan
  # always exits 1 here. Only the Oracle and Kind lines matter.
  node "doc-4, docstring sut/tally/stats.py:5" spec > "$T/plan.json"
  run bash "$CP" "$T/plan.json" "$T/exp.md"
  [[ $output == *"not a child of framer-run"* ]]
  [[ $output != *"in expectations"* && $output != *"Kind"* ]]
  node "docstring sut/tally/stats.py:5" spec > "$T/plan.json"
  run bash "$CP" "$T/plan.json" "$T/exp.md"
  [[ $output != *"in expectations"* && $output != *"Kind"* ]]
  node "docstring sut/tally/stats.py:5" characterization > "$T/plan.json"
  run bash "$CP" "$T/plan.json" "$T/exp.md"
  [[ $output == *"Oracle cites docstring sut/tally/stats.py:5, so intent is found and Kind is spec"* ]]
  node "docstring sut/tally/other.py:9" spec > "$T/plan.json"
  run bash "$CP" "$T/plan.json" "$T/exp.md"
  [[ $output == *"docstring sut/tally/other.py:9 isn't in expectations"* ]]
}

# ---- the skill and agent text ----

@test "docs lane: docstrings and signatures are entries, confidence by specificity, conflicts get briefs" {
  holds agents/framer-docs.md 'docstrings\.py'
  holds agents/framer-docs.md 'Source: docstring sut/'
  holds agents/framer-docs.md 'Args, Returns, Raises'
  holds agents/framer-docs.md 'specific: high'
  holds agents/framer-docs.md 'signature'
  holds agents/framer-docs.md 'docstring that disagrees with the code'
  holds skills/framer-recon/SKILL.md 'docstring'
}

@test "worker: contract first, oracle from the signature and docstring before the body" {
  holds skills/framer-work/SKILL.md '### Contract first'
  holds skills/framer-work/SKILL.md 'before you open the body'
  holds skills/framer-work/SKILL.md 'Oracle: docstring <path>:<line>'
  holds skills/framer-work/SKILL.md 'hypothesis write'
  holds skills/framer-work/SKILL.md 'schemathesis'
  holds agents/framer-worker.md 'contract first'
}

@test "planner: Driver and Oracle may cite a docstring entry" {
  holds skills/framer-plan/SKILL.md 'Source: docstring'
  holds skills/framer-plan/SKILL.md 'docstring <path>:<line>'
}

@test "profiles: the ghostwriter and Schemathesis records were rerun for contract tests" {
  holds profiles/python.md 'hypothesis write tally\.stats\.shorten'
  holds profiles/python.md 'checked: 2026-12-04, fixture sut-ci'
  holds profiles/api.md 'checked: 2026-12-04, sample, Schemathesis'
}

# ---- the fixture: documented functions and one planted mismatch ----

@test "sut-ci: tally/stats.py documents its functions, and shorten's docstring disagrees with its code" {
  f="$REPO/fixtures/sut-ci/06-stats/tree/tally/stats.py"
  [ -f "$f" ]
  run python3 "$DS" "$REPO/fixtures/sut-ci/06-stats/tree" tally/stats.py
  [[ $output == *"functions 3, documented 3, typed 3"* ]]
  run env PYTHONPATH="$REPO/fixtures/sut-ci/06-stats/tree" python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); from tally.stats import shorten; print(len(shorten("internationalization")))' "$REPO/fixtures/sut-ci/06-stats/tree"
  [ "$output" = "13" ]
  holds fixtures/ANSWERS-ci.md 'Planted disagreement: shorten'
}
