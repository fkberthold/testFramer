#!/usr/bin/env bats
# Checked-decision beads (testFramer-6ew.2): framer.sh writer-refill turns
# the probes checked.py found unchecked into test beads, one function each,
# with the guards that reach each probe and the doc that covers it. The
# gate's kill check keeps a new test only if it fails with its probe on by
# an assert, and passes on main.

bats_require_minimum_version 1.5.0

setup_file() {
  local root base
  root="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  load helpers
  python3 -c 'import pytest' 2>/dev/null || skip "no pytest for python3"
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR isolate_home
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR make_fixture_sut
  base="$BATS_FILE_TMPDIR/base"
  "$root/setup_framer.sh" "$base" "$BATS_FILE_TMPDIR/fixture" >/dev/null 2>&1
  mkdir -p "$base/.claude/skills"
  cp -R "$root/skills/framer-run" "$root/skills/framer-plan" "$root/skills/framer-gate" "$root/skills/framer-recon" "$base/.claude/skills/"
  cp "$root/templates/framer/run.env" "$root/templates/framer/stakes.md" "$root/templates/framer/expectations.md" "$base/.framer/"
  printf 'wt/\nlogs/\nrun.env\nstatus\n' >> "$base/.framer/.gitignore"
  printf 'CHECKED_PYTHON=%s\n' "$(command -v python3)" >> "$base/.framer/run.env"
  mkdir -p "$base/sut/pkg" "$base/harness/unit" "$base/.framer/recon" "$base/.framer/checked" "$base/.framer/gain"
  : > "$base/sut/pkg/__init__.py"
  # mean_return's docstring defines its value. spread has an entry. clip
  # has no doc at all. No test reaches report.py: plot_returns draws and
  # stats_table writes html.
  cat > "$base/sut/pkg/stats.py" <<'PY'
"""Return statistics."""


def mean_return(xs):
    """Arithmetic mean of the returns in xs.

    Returns:
        The sum of the returns divided by their count. An empty list gives 0.0.
    """
    if not xs:
        return 0.0
    return sum(xs) / len(xs)


def spread(xs):
    lo = min(xs)
    hi = max(xs)
    if hi > lo and lo > -1:
        return hi - lo
    return 0.0


def clip(x):
    if x > 1:
        return 1
    return x
PY
  cat > "$base/sut/pkg/report.py" <<'PY'
def plot_returns(xs):
    """Draw the returns as bars."""
    if xs:
        print("#" * len(xs))
    return len(xs)


def stats_table(xs):
    rows = "".join("<tr><td>%s</td></tr>" % x for x in xs)
    return "<table>" + rows + "</table>"
PY
  # Both measures have values, so the full stop stays off.
  printf '#id\tfile\tline\tstatus\tmutation\npkg.stats.x_clip__mutmut_1\tsut/pkg/stats.py\t25\tkilled\tx\n' > "$base/.framer/gain/mutants-before.tsv"
  printf '{"totals": {"after": {"all": {"checked": 7, "unchecked": 9}}}}\n' > "$base/.framer/checked/checked.json"
  printf '# pkg\n\nCall `pkg.stats.mean_return(xs)` to get the average of a list of returns, the sum divided by the count.\n' > "$base/sut/README.md"
  printf 'from pkg import stats\n\n\ndef test_seed():\n    """Driver: stake 1\n    Proves: x\n    Oracle: doc-1\n    Kind: spec\n    """\n    assert stats.mean_return([1.0]) is not None\n' > "$base/harness/unit/test_seed.py"
  printf 'STATUS: done\nRISK: sut/pkg/stats.py, sut/pkg/report.py\n---\n' > "$base/.framer/recon/stakes.md"
  cat >> "$base/.framer/expectations.md" <<'EOF'

### doc-1 (rank 2) [claude]
Claim: `spread` gives the highest return less the lowest, and 0.0 when a return is -100% or worse.
Source: sut/README.md:3
Layer: unit
Area: sut/pkg/stats.py
Confidence: low, a stand-in for the fixture
EOF
  # checked.py's results, as a run would leave them: each probe's id from
  # checked.py probes, and a state this fixture picks.
  python3 "$root/skills/framer-run/checked.py" probes "$base" > "$BATS_FILE_TMPDIR/probes.tsv" 2>/dev/null
  python3 - "$BATS_FILE_TMPDIR/probes.tsv" "$base/.framer/checked/results.json" <<'PY'
import csv, json, sys
rows = list(csv.DictReader(open(sys.argv[1]), delimiter="\t"))
unchecked = {"mean_return", "clip"}
out = []
for r in rows:
    q, k = r["qual"], r["kind"]
    if r["file"].endswith("report.py"):
        st = "not reached"
    elif q in unchecked:
        st = "unchecked"
    elif q == "spread" and k == "cond" and r["text"] == "lo > -1" and r["side"] == "T":
        st = "unchecked"
    else:
        st = "checked"
    n = 3 if st == "unchecked" else 0
    out.append(dict(r, line=int(r["line"]), col=int(r["col"]), before=st, after=st, reach_sut=n, reach_harness=0,
                    by_before="", by_after="", how="assert" if st == "checked" else "", secs=0.0,
                    tests=["sut/tests/test_stats.py::test_runs"] * n))
json.dump(out, open(sys.argv[2], "w"))
PY
  git -C "$base" add -f .claude .framer sut harness
  git -C "$base" commit -qm "install rig"
  export HOME XDG_CONFIG_HOME GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
  export BASE=$base
}

setup() {
  W="$BATS_TEST_TMPDIR/work"
  cp -a "$BASE" "$W"
  cd "$W" || return 1
}

fr() { bash "$W/.claude/skills/framer-run/framer.sh" "$@"; }
wr() { python3 "$W/.claude/skills/framer-run/writer.py" "$@"; }
desc_of() { bd show "$1" --json </dev/null | jq -r '.[0].description'; }

P=sut/pkg/stats.py:mean_return:4:1

# The run after go: the epic and framer-cap-entry merged, one unit test merged.
approved() {
  echo "BUILD_START=$(( $(date +%s) - 1200 ))" >> .framer/run.env
  cat > .framer/plan.json <<'EOF'
{"nodes": [
  {"key": "run", "id": "framer-run", "title": "Run", "type": "epic", "priority": 2, "description": "run"},
  {"key": "entry", "id": "framer-cap-entry", "title": "Capability: entry", "labels": ["capability"], "priority": 1, "description": "x\n\nFiles: harness/run"},
  {"key": "seed", "id": "framer-unit-seed", "title": "Unit seed", "labels": ["test", "layer:unit"], "priority": 0, "description": "x\n\nFiles: harness/unit/test_seed.py"}],
 "edges": [
  {"from_key": "entry", "to_key": "run", "type": "parent-child"},
  {"from_key": "seed", "to_key": "run", "type": "parent-child"},
  {"from_key": "seed", "to_key": "entry", "type": "blocks"}]}
EOF
  bd create --graph .framer/plan.json >/dev/null </dev/null
  bd close framer-cap-entry framer-unit-seed --force --reason x >/dev/null </dev/null
  echo "PLAN_GO=$(date +%s)" >> .framer/run.env
}

# branch ID FILE: bead/ID adds harness/unit/FILE from stdin.
branch() {
  git checkout -qb "bead/$1"
  cat > "harness/unit/$2"
  git add "harness/unit/$2" && git commit -qm "$1"
  git checkout -q main
}

GOOD='from pkg import stats


def test_mean_by_hand():
    """Driver: probe x
    Proves: the mean of two returns
    Oracle: doc-2
    Kind: spec
    """
    # (0.01 + 0.03) / 2 = 0.02, worked by hand from the docstring.
    assert abs(stats.mean_return([0.01, 0.03]) - 0.02) < 1e-12


def test_mean_of_none_is_zero():
    """Driver: probe x
    Proves: an empty list gives 0.0
    Oracle: doc-2
    Kind: spec
    """
    assert stats.mean_return([]) == 0.0
'

@test "writer-refill: one bead a function, with each probe's id, its guards, its doc and the kept-only-if rule" {
  approved
  run fr writer-refill
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"writer: framer-unit-chk-stats-mean-return from 4 unchecked, 0 crash-only and 0 unreached probes in sut/pkg/stats.py:mean_return"* ]]
  [[ $output == *"writer: framer-unit-chk-stats-spread from 1 unchecked"* ]]
  [[ $output == *"writer-refill: 4 beads drafted, check-plan ok: 4 nodes"* ]]
  # Data first, then html, then plot.
  [[ $output == *"chk-stats-spread"*"chk-report-stats-table"*"chk-report-plot-returns"* ]]
  d=$(desc_of framer-unit-chk-stats-mean-return)
  # Every probe, function first, with what a test must check.
  [[ $d == *"- probe $P:fn:zero: With this probe on, \`mean_return\` returns a zero of the value's own type"* ]]
  [[ $d == *"- probe sut/pkg/stats.py:mean_return:10:5:arm:F: Line 10 \`if not xs\`: forcing it true where the tests take it false"* ]]
  [[ $d == *"Driver: probe $P:fn:zero, probe $P:fn:none, probe sut/pkg/stats.py:mean_return:10:5:arm:T, probe sut/pkg/stats.py:mean_return:10:5:arm:F"* ]]
  # The doc passages: the docstring, then the README's prose.
  [[ $d == *"Doc: docstring sut/pkg/stats.py:5"$'\n'"> Arithmetic mean of the returns in xs."* ]]
  [[ $d == *"> The sum of the returns divided by their count. An empty list gives 0.0."* ]]
  [[ $d == *"Doc: sut/README.md:3"$'\n'"> Call \`pkg.stats.mean_return(xs)\` to get the average"* ]]
  [[ $d == *"never from running the SUT"* ]]
  [[ $d == *"Oracle: doc-2"$'\n'"Kind: spec"$'\n'"Files: harness/unit/test_checked_stats_mean_return.py"* ]]
  bd show framer-unit-chk-stats-mean-return --json </dev/null | jq -e '.[0].labels | index("writer") and index("test") and index("layer:unit")'
  # The new doc entry quotes the docstring, so check-plan and provenance know it.
  grep -q '^### doc-2 (rank 2) \[claude\]$' .framer/expectations.md
  grep -q '^Source: docstring sut/pkg/stats.py:5$' .framer/expectations.md
  # spread's condition sits behind its first operand, and doc-1 covers spread.
  d=$(desc_of framer-unit-chk-stats-spread)
  echo "$d"
  [[ $d == *"- probe sut/pkg/stats.py:spread:18:20:cond:T: Line 18 \`lo > -1\`, an operand of \`and\`"*"Path: \`hi > lo\` is true (line 18)."* ]]
  [[ $d == *"Oracle: doc-1"* ]]
  # clip has no doc, so no bead. A plot function's only target is its None probe.
  s=$(cat .framer/beads/writer/T*/skipped.tsv)
  [[ $s == *"sut/pkg/stats.py:clip"$'\t'"no doc passage"* ]]
  [[ $s == *"sut/pkg/report.py:plot_returns:1:1:fn:zero"$'\t'"plot code: only its returns-a-figure probe is a target"* ]]
  d=$(desc_of framer-unit-chk-report-plot-returns)
  [[ $d == *"Driver: probe sut/pkg/report.py:plot_returns:1:1:fn:none"$'\n'* ]]
  [[ $d == *"the oracle is at most that it returns a figure without raising"* ]]
  # The html function needs no doc. Its oracle is properties, from an inv entry.
  d=$(desc_of framer-unit-chk-report-stats-table)
  [[ $d == *"the oracle is properties, never exact strings: the output parses under a strict HTML5 parser"* ]]
  [[ $d =~ Oracle:\ (inv-[0-9]+) ]]
  grep -A1 "^### ${BASH_REMATCH[1]} (rank 3) \[frank\]$" .framer/expectations.md | grep -q "^Claim: \`stats_table\`'s output parses under a strict HTML5 parser"
}

@test "writer-refill: a second pass drafts nothing while the beads are open, and nothing before go" {
  run fr writer-refill
  [ "$status" -eq 1 ]
  [[ $output == *"the plan isn't approved yet"* ]]
  approved
  fr writer-refill >/dev/null
  run fr writer-refill
  [ "$status" -eq 0 ]
  [[ $output == *"writer-refill: nothing to draft."* ]]
  grep -q "framer-unit-chk-stats-mean-return holds it" .framer/beads/writer/T*-2/skipped.tsv
}

@test "check: a test that fails with each probe on by an assert, and passes on main, is kept" {
  branch framer-unit-chk-x test_checked_x.py <<<"$GOOD"
  run wr check "$W" framer-unit-chk-x --driver "probe $P:fn:zero, probe $P:fn:none, probe sut/pkg/stats.py:mean_return:10:5:arm:F"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"caught probe $P:fn:zero by harness/unit/test_checked_x.py::test_mean_by_hand (assert)"* ]]
  # None minus 0.02 crashes the first test. The second asserts None isn't 0.0.
  [[ $output == *"caught probe $P:fn:none by harness/unit/test_checked_x.py::test_mean_of_none_is_zero (assert)"* ]]
  [[ $output == *"caught probe sut/pkg/stats.py:mean_return:10:5:arm:F by harness/unit/test_checked_x.py::test_mean_by_hand"* ]]
  [[ $output == *"writer: 3 of 3 probes caught by 2 new tests"* ]]
  grep -qP "^caught\t$P:fn:zero\tharness/unit/test_checked_x.py::test_mean_by_hand\tassert$" .framer/logs/kill/framer-unit-chk-x.probes
  # The working tree is untouched, and the check's own worktree is gone.
  ! grep -q framer_probe sut/pkg/stats.py
  [ ! -d .framer/wt/probe-framer-unit-chk-x ]
}

@test "check: a relative root works, as writer.py check . ID (testFramer-6ew.6)" {
  branch framer-unit-chk-x test_checked_x.py <<<"$GOOD"
  cd "$W"
  run wr check . framer-unit-chk-x --driver "probe $P:fn:zero, probe $P:fn:none"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"writer: 2 of 2 probes caught by 2 new tests"* ]]
}

@test "check: a probe the tests catch only by a crash is incidental, so the bead goes back" {
  branch framer-unit-chk-x test_checked_x.py <<<"$GOOD"
  run wr check "$W" framer-unit-chk-x --driver "probe $P:fn:zero, probe sut/pkg/stats.py:mean_return:10:5:arm:T"
  echo "$output"
  [ "$status" -eq 1 ]
  # Forcing the empty guard false divides by zero. No assert sees it.
  [[ $output == *"survived probe sut/pkg/stats.py:mean_return:10:5:arm:T: harness/unit/test_checked_x.py::test_mean_of_none_is_zero only crashed (crash:ZeroDivisionError), an incidental catch"* ]]
  grep -qP "^incidental\tsut/pkg/stats.py:mean_return:10:5:arm:T\t" .framer/logs/kill/framer-unit-chk-x.probes
}

@test "check: a test that pins nothing the probe changes, or fails on main, isn't kept" {
  branch framer-unit-chk-x test_checked_x.py <<'PY'
from pkg import stats


def test_mean_runs():
    assert stats.mean_return([0.01, 0.03]) is not None


def test_mean_wrong():
    assert stats.mean_return([0.01, 0.03]) == 0.03
PY
  run wr check "$W" framer-unit-chk-x --driver "probe $P:fn:zero"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"not kept harness/unit/test_checked_x.py::test_mean_wrong: fails on main (assert), with no strict xfail marker"* ]]
  [[ $output == *"survived probe $P:fn:zero: no new test fails with it on"* ]]
  [[ $output == *"not kept harness/unit/test_checked_x.py::test_mean_runs: catches none of the bead's probes by an assert"* ]]
}

@test "check: a strict expected failure on main is kept when its probe turns it into a pass" {
  # A stand-in for a doc the code breaks: the test expects 0.0, main gives
  # 0.5, so it strict-xfails. The zero probe gives 0.0 and it passes, which
  # pytest's strict marker turns into a failure.
  branch framer-unit-chk-x test_checked_x.py <<'PY'
import pytest
from pkg import stats


@pytest.mark.xfail(strict=True, reason="doc-2 real bug: sut/pkg/stats.py:12 stand-in")
def test_mean_pinned():
    assert stats.mean_return([0.0, 1.0]) == 0.0
PY
  run wr check "$W" framer-unit-chk-x --driver "probe $P:fn:zero"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"caught probe $P:fn:zero by harness/unit/test_checked_x.py::test_mean_pinned (xpass-strict)"* ]]
}

@test "kill-check: a drafted bead whose probe survives goes back, and its caught probes land in the log" {
  approved
  fr writer-refill >/dev/null
  B=framer-unit-chk-stats-mean-return
  branch "$B" test_checked_stats_mean_return.py <<<"$GOOD"
  run fr kill-check "$B"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"caught probe $P:fn:zero by "* ]]
  [[ $output == *"survived probe sut/pkg/stats.py:mean_return:10:5:arm:T:"* ]]
  [[ $output != *"not a survivor bead"* ]]
  [ -s ".framer/logs/kill/$B.probes" ]
}

@test "pick: a probe a merged bead caught at the gate is left, so the next pass skips it" {
  approved
  fr writer-refill >/dev/null
  bd close framer-unit-chk-stats-mean-return --force --reason x >/dev/null </dev/null
  mkdir -p .framer/logs/kill
  printf 'caught\t%s:fn:zero\tharness/unit/test_checked_stats_mean_return.py::test_mean_by_hand\tassert\n' "$P" > .framer/logs/kill/framer-unit-chk-stats-mean-return.probes
  bd list --all --limit 0 --json </dev/null > "$BATS_TEST_TMPDIR/beads.json"
  run wr targets "$W" "$BATS_TEST_TMPDIR/beads.json"
  [ "$status" -eq 0 ]
  [[ $output == *"$P:fn:zero"$'\t-\tleft\t'"framer-unit-chk-stats-mean-return caught it at the gate and merged"* ]]
  [[ $output == *"$P:fn:none"$'\t'"sut/pkg/stats.py:mean_return"$'\t'"unchecked"* ]]
}

# --- The full stop (testFramer-6ew.5) ---

@test "measures: no scored mutant or no measured probe stops the run, and says why" {
  run fr measures
  [ "$status" -eq 0 ]
  [[ $output == "measures: ok, 1 mutants scored, 16 probes reached and measured" ]]
  printf '#id\tfile\tline\tstatus\tmutation\nm1\tsut/pkg/stats.py\t25\tno-tests\tx\n' > .framer/gain/mutants-before.tsv
  printf '{"not_measured": "no Python file on the RISK line"}\n' > .framer/checked/checked.json
  run fr measures
  [ "$status" -eq 1 ]
  [[ $output == *"STOP: recon's mutation run scored no mutant: .framer/gain/mutants-before.tsv holds none killed or survived"* ]]
  [[ $output == *"STOP: checked decisions measured no probe: no Python file on the RISK line"* ]]
  rm .framer/gain/mutants-before.tsv .framer/checked/checked.json
  run fr measures
  [ "$status" -eq 1 ]
  [[ $output == *"STOP: recon's mutation run scored no mutant: no .framer/gain/mutants-before.tsv"* ]]
  [[ $output == *"STOP: checked decisions measured no probe: no .framer/checked/checked.json"* ]]
}

# 2026-12-09, demo-qs-2: Claude Code stops a background task after about 32
# minutes and the baseline needed about 36, so the planner's measure died.
# --run starts checked.py detached once and says WAIT until checked.json lands.
@test "measures --run: starts the checked baseline detached once, and says WAIT until it lands" {
  rm -f .framer/checked/checked.json
  printf 'import sys, time\ntime.sleep(60)\n' > "$W/.claude/skills/framer-run/checked.py"
  run fr measures --run
  [ "$status" -eq 3 ]
  [[ $output == "WAIT: checked decisions running in the background, pid "*", 0 min so far, log .framer/logs/checked/run.log."* ]]
  pid=$(cat .framer/checked/run.pid)
  kill -0 "$pid"
  # Its own session, so the caller's end doesn't take it down.
  [ "$(ps -o sid= -p "$pid" | tr -d ' ')" = "$pid" ]
  run fr measures --run
  [ "$status" -eq 3 ]
  [ "$(cat .framer/checked/run.pid)" = "$pid" ]
  kill "$pid"
  printf '{"totals": {"after": {"all": {"checked": 3, "unchecked": 2}}}}\n' > .framer/checked/checked.json
  run fr measures --run
  [ "$status" -eq 0 ]
  [[ $output == "measures: ok, "*"5 probes reached and measured" ]]
}

@test "measures: go is refused, and the status line and the page say STOPPED" {
  approved
  printf 'STATUS: final 9/9 lanes 14:12\n' > .framer/report.md
  sed -i '/^PLAN_GO=/d' .framer/run.env
  printf '{"totals": {"after": {"all": {"checked": 0, "unchecked": 0}}}}\n' > .framer/checked/checked.json
  run fr go
  [ "$status" -eq 1 ]
  [[ $output == *"STOP: checked decisions measured no probe: .framer/checked/checked.json reached none"* ]]
  ! grep -q '^PLAN_GO=' .framer/run.env
  grep -q 'STOPPED: checked decisions measured no probe' .framer/status
  jq -e '.status | test("STOPPED: checked decisions")' .framer/progress.json
  # Fixed, go goes through.
  printf '{"totals": {"after": {"all": {"checked": 2, "unchecked": 1}}}}\n' > .framer/checked/checked.json
  run fr go
  [ "$status" -eq 0 ]
  grep -q '^PLAN_GO=' .framer/run.env
}

# Smoke run cc-smoke-1, 2026-12-11: recon's mutation run was still going
# when the plan checked the measures, and the page showed "can't plan or
# wrap" as a block. A run in progress is a wait, not a stop.
@test "measures: a mutation run still going is a wait, with no STOPPED and no block, and a stale one stops" {
  approved
  printf 'STATUS: final 9/9 lanes 14:12\n' > .framer/report.md
  sed -i '/^PLAN_GO=/d' .framer/run.env
  rm -f .framer/gain/mutants-before.tsv
  mkdir -p .framer/recon
  printf 'STATUS: running\nUPDATED: 14:20\n---\n' > .framer/recon/mutation.md
  run fr measures
  [ "$status" -eq 3 ]
  [[ $output == *"WAIT: recon's mutation run is still going"* ]]
  [[ $output != *"STOP: recon's mutation run"* ]]
  fr status >/dev/null
  ! grep -q "STOPPED: recon's mutation run" .framer/status
  grep -q "waiting on recon's mutation run" .framer/status
  ! grep -q measures-mutation .framer/blocks.tsv 2>/dev/null
  # A lane file untouched for over 20 minutes is a run that died.
  touch -d '25 minutes ago' .framer/recon/mutation.md
  run fr measures
  [ "$status" -eq 1 ]
  [[ $output == *"STOP: recon's mutation run scored no mutant"* ]]
}

@test "measures: checked decisions not available for the language is no stop, and ok says so" {
  approved
  printf 'STATUS: final 9/9 lanes 14:12\n' > .framer/report.md
  sed -i '/^PLAN_GO=/d' .framer/run.env
  printf '{"not_measured": "checked decisions measure Python only, and sut/ has no Python file", "not_available": "language"}\n' > .framer/checked/checked.json
  run fr measures --run
  [ "$status" -eq 0 ]
  [[ $output == "measures: ok, "*" mutants scored, checked decisions not available: checked decisions measure Python only"* ]]
  fr status >/dev/null
  ! grep -q STOPPED .framer/status
  ! grep -q measures-checked .framer/blocks.tsv 2>/dev/null
}

@test "measures: wrap can't finish while a measure is missing" {
  approved
  rm .framer/gain/mutants-before.tsv
  run fr record wrap
  [ "$status" -eq 1 ]
  [[ $output == *"STOP: recon's mutation run scored no mutant"* ]]
  [ -z "$(git log --grep='framer: record wrap' --format=%h)" ]
}

@test "measures: the plan skill checks both measures before it drafts" {
  grep -q '^bash "$ROOT/.claude/skills/framer-run/framer.sh" measures --run$' "$W/.claude/skills/framer-plan/SKILL.md"
  grep -q 'On any `STOP:` line, draft nothing' "$W/.claude/skills/framer-plan/SKILL.md"
}

# --- The completeness share (testFramer-6ew.5) ---

@test "check-plan: a whole plan with no bead on a probe or survivor fails the share, and passes with one" {
  approved
  cp .framer/expectations.md "$BATS_TEST_TMPDIR/exp.md"
  run bash .claude/skills/framer-plan/check-plan.sh .framer/plan.json "$BATS_TEST_TMPDIR/exp.md"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"completeness share: 0 of 1 test and reserve beads target a probe or survivor, and COMPLETENESS_SHARE 30% needs 1"* ]]
  jq '.nodes += [{"key": "w", "id": "framer-unit-chk-stats-spread", "title": "Checked decisions: spread", "labels": ["test", "writer", "layer:unit"], "priority": 2, "description": "A test that holds spread to its doc so its unchecked operand fails a new test by an assert.\n\nDriver: probe sut/pkg/stats.py:spread:18:20:cond:T\nOracle: doc-1\nKind: spec\nFiles: harness/unit/test_checked_stats_spread.py\nProof: framer.sh kill-check"}] | .edges += [{"from_key": "w", "to_key": "run", "type": "parent-child"}, {"from_key": "w", "to_key": "entry", "type": "blocks"}]' .framer/plan.json > "$BATS_TEST_TMPDIR/plan.json"
  cp "$BATS_TEST_TMPDIR/plan.json" .framer/plan.json
  # The fixture's plan has other problems. The share's line is gone.
  run bash .claude/skills/framer-plan/check-plan.sh .framer/plan.json "$BATS_TEST_TMPDIR/exp.md"
  echo "$output"
  [[ $output != *"completeness share"* ]]
  COMPLETENESS_SHARE=100 run bash .claude/skills/framer-plan/check-plan.sh .framer/plan.json "$BATS_TEST_TMPDIR/exp.md"
  [[ $output == *"completeness share: 1 of 2 test and reserve beads target a probe or survivor, and COMPLETENESS_SHARE 100% needs 2"* ]]
  COMPLETENESS_SHARE=0 run bash .claude/skills/framer-plan/check-plan.sh .framer/plan.json "$BATS_TEST_TMPDIR/exp.md"
  [[ $output != *"completeness share"* ]]
}

# QA [frank 2026-12-08]: the share counts distinct, real, open targets, so
# padding the plan with beads on one probe, or on made-up or closed ones,
# can't pass it.
@test "check-plan: two beads on one target fail and count once, and a made-up or closed target fails" {
  approved
  cp .framer/expectations.md "$BATS_TEST_TMPDIR/exp.md"
  bead() { printf '{"key": "%s", "id": "framer-unit-chk-%s", "title": "Checked decisions: %s", "labels": ["test", "writer", "layer:unit"], "priority": 2, "description": "A test that holds spread to its doc.\\n\\nDriver: %s\\nOracle: doc-1\\nKind: spec\\nFiles: harness/unit/test_chk_%s.py\\nProof: framer.sh kill-check"}' "$1" "$1" "$1" "$2" "$1"; }
  p='probe sut/pkg/stats.py:spread:18:20:cond:T'
  jq --argjson a "$(bead a "$p")" --argjson b "$(bead b "$p")" '.nodes += [$a, $b] | .edges += [{"from_key": "a", "to_key": "run", "type": "parent-child"}, {"from_key": "b", "to_key": "run", "type": "parent-child"}, {"from_key": "a", "to_key": "entry", "type": "blocks"}, {"from_key": "b", "to_key": "entry", "type": "blocks"}]' .framer/plan.json > "$BATS_TEST_TMPDIR/plan.json"
  cp "$BATS_TEST_TMPDIR/plan.json" .framer/plan.json
  COMPLETENESS_SHARE=100 run bash .claude/skills/framer-plan/check-plan.sh .framer/plan.json "$BATS_TEST_TMPDIR/exp.md"
  echo "$output"
  [[ $output == *"framer-unit-chk-a and framer-unit-chk-b both target $p"* ]]
  [[ $output == *"completeness share: 1 of 3 test and reserve beads target a probe or survivor"* ]]
  # A made-up probe and a closed one fail as not open.
  jq '(.nodes[] | select(.id == "framer-unit-chk-b") | .description) |= sub("Driver: [^\\n]*"; "Driver: probe sut/pkg/stats.py:nothere:1:1:fn:zero")' .framer/plan.json > "$BATS_TEST_TMPDIR/p2.json"
  cp .framer/plan.json "$BATS_TEST_TMPDIR/p1.json"
  cp "$BATS_TEST_TMPDIR/p2.json" .framer/plan.json
  run bash .claude/skills/framer-plan/check-plan.sh .framer/plan.json "$BATS_TEST_TMPDIR/exp.md"
  [[ $output == *"framer-unit-chk-b: probe sut/pkg/stats.py:nothere:1:1:fn:zero is not an open target"* ]]
  closed=$(jq -r '[.[] | select(.after == "checked")][0].id // empty' .framer/checked/results.json)
  [ -n "$closed" ]
  if [[ -n $closed ]]; then
    jq --arg c "$closed" '(.nodes[] | select(.id == "framer-unit-chk-b") | .description) |= sub("Driver: [^\\n]*"; "Driver: probe " + $c)' "$BATS_TEST_TMPDIR/p1.json" > .framer/plan.json
    run bash .claude/skills/framer-plan/check-plan.sh .framer/plan.json "$BATS_TEST_TMPDIR/exp.md"
    [[ $output == *"framer-unit-chk-b: probe $closed is not an open target"* ]]
  fi
}

@test "dispatch: with nothing ready, it drafts checked-decision beads while the checked share is under target" {
  approved
  run fr dispatch
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"framer-unit-chk-stats-mean-return"* ]]
  [ "$(bd list --label writer --status in_progress --json </dev/null | jq length)" -eq 3 ]
  # Met, it drafts no more.
  echo "CHECKED_TARGET=40" >> .framer/run.env
  bd list --all --limit 0 --json </dev/null > "$BATS_TEST_TMPDIR/beads.json"
  run wr met "$W" "$BATS_TEST_TMPDIR/beads.json" 40
  [ "$status" -eq 0 ]
  [[ $output == "writer: 7 of 16 reached probes checked (43.8%), target 40%" ]]
}

# --- Target-driven drafting (testFramer-6ew.5) ---

@test "check-plan: every test and reserve bead names a target, so a stake alone isn't enough" {
  approved
  jq '(.nodes[] | select(.id == "framer-unit-seed") | .description) = "A seed test that names only a stake and so has no target to close.\n\nDriver: stake 1\nOracle: docstring sut/pkg/stats.py:5\nKind: spec\nFiles: harness/unit/test_seed.py\nProof: x"' .framer/plan.json > "$BATS_TEST_TMPDIR/plan.json"
  run bash .claude/skills/framer-plan/check-plan.sh "$BATS_TEST_TMPDIR/plan.json" .framer/expectations.md
  [[ $output == *"framer-unit-seed: names no target: a probe, survivor, hole, entry or pick. No target, no bead"* ]]
  # Every bead writer.py drafts names its probes.
  fr writer-refill >/dev/null
  [ "$(jq '[.nodes[] | select(.description | test("\nDriver: probe ") | not)] | length' .framer/beads/writer/T*/graph.json)" -eq 0 ]
}

@test "writer-refill: drafting stops when the open targets run out, with the cap far above" {
  approved
  echo "PLAN_MAX_BEADS=80" >> .framer/run.env
  run fr writer-refill
  [[ $output == *"writer-refill: 4 beads drafted"* ]]
  run fr writer-refill
  [[ $output == *"writer-refill: nothing to draft."* ]]
  bd list --all --limit 0 --json </dev/null > "$BATS_TEST_TMPDIR/beads.json"
  run wr next "$W" "$BATS_TEST_TMPDIR/beads.json"
  [ "$status" -eq 1 ]
  [[ $output == "writer: no open target with an oracle is left that an open bead doesn't hold" ]]
  # clip has no oracle, so it's a recorded gap, never a bead.
  grep -qP '^sut/pkg/stats.py:clip\tno oracle\t' .framer/writer-gaps.tsv
}

@test "targets: a probe a bead's notes or the code shows unkillable is set aside with why" {
  bd list --all --limit 0 --json </dev/null > "$BATS_TEST_TMPDIR/beads.json"
  jq --arg p "$P:fn:none" '. + [{"id": "framer-unit-x", "status": "closed", "labels": ["writer"], "description": "", "notes": ("[claude] unkillable: " + $p + ": None and 0.0 compare the same here")}]' "$BATS_TEST_TMPDIR/beads.json" > "$BATS_TEST_TMPDIR/b2.json"
  run wr targets "$W" "$BATS_TEST_TMPDIR/b2.json"
  [[ $output == *"$P:fn:none"$'\t-\tleft\t'"unkillable: None and 0.0 compare the same here (framer-unit-x)"* ]]
  # Both ways of flat's if run the same code.
  printf 'def flat(x):\n    if x:\n        return 1\n    else:\n        return 1\n' > sut/pkg/flat.py
  jq '. + [{"id": "sut/pkg/flat.py:flat:2:5:arm:T", "file": "sut/pkg/flat.py", "qual": "flat", "line": 2, "col": 5, "kind": "arm", "node": "if", "side": "T", "text": "x", "after": "unchecked", "reach_sut": 1, "reach_harness": 0, "tests": []}]' .framer/checked/results.json > "$BATS_TEST_TMPDIR/r.json"
  cp "$BATS_TEST_TMPDIR/r.json" .framer/checked/results.json
  run wr targets "$W" "$BATS_TEST_TMPDIR/beads.json"
  [[ $output == *"sut/pkg/flat.py:flat:2:5:arm:T"$'\t-\tleft\t'"unkillable: both ways run the same code"* ]]
}

# --- One bead can close another's targets (testFramer-6ew.5) ---

# closes <probe>...: a merged bead's re-probe caught each one by an assert.
closes() {
  printf '# probe\tfile\tbead\ttest\tminute\tresult\n' > .framer/gain/probe-kills.tsv
  for p in "$@"; do printf '%s\tsut/pkg/stats.py\tframer-unit-seed\tharness/unit/test_seed.py::test_seed\t-\tcaught\n' "$p" >> .framer/gain/probe-kills.tsv; done
}

@test "dispatch: a bead whose every target another merge closed is superseded, naming the merge" {
  approved
  echo "WORKER_CAP=10" >> .framer/run.env
  fr writer-refill >/dev/null
  closes "$P:fn:zero" "$P:fn:none" sut/pkg/stats.py:mean_return:10:5:arm:T sut/pkg/stats.py:mean_return:10:5:arm:F
  run fr dispatch
  echo "$output"
  [[ $output == *"superseded framer-unit-chk-stats-mean-return: probe $P:fn:zero by framer-unit-seed"* ]]
  [[ $output != *$'\n'"framer-unit-chk-stats-mean-return"$'\n'* ]]
  [ "$(bd show framer-unit-chk-stats-mean-return --json </dev/null | jq -r '.[0].status')" = closed ]
  bd show framer-unit-chk-stats-mean-return --json </dev/null | jq -e '.[0].labels | index("superseded")'
  grep -qP '^framer-unit-chk-stats-mean-return\tprobe .*by framer-unit-seed' .framer/superseded.tsv
}

@test "dispatch: a bead with some targets closed is narrowed to the open ones" {
  approved
  echo "WORKER_CAP=10" >> .framer/run.env
  fr writer-refill >/dev/null
  closes "$P:fn:zero" "$P:fn:none"
  run fr dispatch
  echo "$output"
  [[ $output == *"narrowed framer-unit-chk-stats-mean-return"* ]]
  d=$(desc_of framer-unit-chk-stats-mean-return)
  [[ $d == *$'\n'"Driver: probe sut/pkg/stats.py:mean_return:10:5:arm:T, probe sut/pkg/stats.py:mean_return:10:5:arm:F"$'\n'* ]]
  [[ $d != *"- probe $P:fn:zero:"* ]]
  [ "$(bd show framer-unit-chk-stats-mean-return --json </dev/null | jq -r '.[0].status')" = in_progress ]
}

@test "check: a new test that closes no target still open is redundant, so it isn't kept" {
  approved
  branch framer-unit-chk-x test_checked_x.py <<<"$GOOD"
  closes "$P:fn:zero"
  bd list --all --limit 0 --json </dev/null > "$BATS_TEST_TMPDIR/beads.json"
  run wr check "$W" framer-unit-chk-x --driver "probe $P:fn:zero" --beads "$BATS_TEST_TMPDIR/beads.json"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"closed probe $P:fn:zero already, by framer-unit-seed"* ]]
  [[ $output == *"not kept: every probe bead/framer-unit-chk-x names is closed, so its new tests close no open target and are redundant"* ]]
}

@test "targets: a probe checked only by a crash stays open, so a bead adding the assert is an upgrade" {
  jq '(.[] | select(.qual == "spread" and .kind == "fn" and .side == "zero")) |= (.after = "checked" | .how = "crash:ZeroDivisionError")' .framer/checked/results.json > "$BATS_TEST_TMPDIR/r.json"
  cp "$BATS_TEST_TMPDIR/r.json" .framer/checked/results.json
  bd list --all --limit 0 --json </dev/null > "$BATS_TEST_TMPDIR/beads.json"
  run wr targets "$W" "$BATS_TEST_TMPDIR/beads.json"
  [[ $output == *"sut/pkg/stats.py:spread:15:1:fn:zero"$'\t'"sut/pkg/stats.py:spread"$'\t'"unchecked"* ]]
  # A probe checked by an assert is closed, so it's no target.
  [[ $output != *"sut/pkg/stats.py:spread:15:1:fn:none"* ]]
  approved
  fr writer-refill >/dev/null
  [[ $(desc_of framer-unit-chk-stats-spread) == *"\`spread\`: a test catches this probe (fn zero) only by a crash or timeout (crash:ZeroDivisionError), so no assert checks it yet."* ]]
}
