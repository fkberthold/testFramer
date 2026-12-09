#!/usr/bin/env bats
# The report page (testFramer-1mq.4): one HTML page, the export's front
# door, built like the docs. Tables come from facts.json, sentences are
# prose records in slots, and a number nobody measured says not measured.

bats_require_minimum_version 1.5.0

setup() {
  load "$BATS_TEST_DIRNAME/../../tests/helpers"
  isolate_home
  S="$BATS_TEST_DIRNAME"
  R="$BATS_TEST_TMPDIR/run"
  mkdir -p "$R/.framer" "$R/harness/e2e" "$R/sut/app"
  cp "$BATS_TEST_DIRNAME/../../tests/fixtures/docs-data/gain-run12-final.md" "$R/.framer/gain.md"
  printf 'SUT_URL=https://github.com/example/app.git\nSUT_COMMIT=66e0161d5388b20b12503598808cc51fa0280a59\n' > "$R/.framer/sut.env"
  printf 'def parse(args):\n    if args.a and args.i and args.x:\n        raise SystemExit(2)\n' > "$R/sut/app/cli.py"
  cat > "$R/harness/e2e/test_args.py" <<'EOF'
import pytest


@pytest.mark.xfail(strict=True, reason="doc-1 real bug: -a with -i passes validation")
def test_two_devices_refused(run_cli):
    assert run_cli(["-a", "-i"]).exit_code == 2


def test_help_works(run_cli):
    assert run_cli(["-h"]).exit_code == 0
EOF
  cat > "$R/.framer/expectations.md" <<'EOF'
# Expectations

### doc-1 (rank 1) [claude]
Claim: app given -a and -i together exits 2.
Source: sut/app/cli.py:3
Area: sut/app/cli.py
Conflict: sut/app/cli.py:2 checks all three flags, so -a -i passes [claude]
EOF
  {
    printf 'file\ttest\tdriver\tproves\toracle\tkind\tlines\tbranches\tonly\treruns_passed\treruns_run\tkills\tkills_run\tunique_kills\tonly_branches\tverdict\tflag\n'
    printf 'harness/e2e/test_args.py\ttest_two_devices_refused\tdoc-1\tapp -a -i exits 2\tdoc-1\tspec\t10\t2\t1\t3\t3\t2\t9\t2\t1\texpected failure\t\n'
    printf 'harness/e2e/test_args.py\ttest_help_works\thotspot sut/app/cli.py\thelp exits 0\tdoc-2\tspec\t10\t2\t1\t3\t3\t1\t9\t1\t0\tkeep\t\n'
  } > "$R/harness/trace.tsv"
  printf '# Gate log\n\n## T+7 auto framer-cap-entry\nMerge: `e4e09b1`, entry\n' > "$R/.framer/gate-log.md"
  git -C "$R" init -q
  python3 "$S/facts.py" "$R" >/dev/null
}

P() { python3 "$S/prose.py" "$@"; }
page() { python3 "$S/report.py" render "$R" "$R/report.html"; }

@test "facts: a strict expected failure in TRACE is a bug with its test line, reason, entry, rule and SUT line" {
  run python3 "$S/facts.py" "$R" --print
  [ "$status" -eq 0 ]
  echo "$output" > "$BATS_TEST_TMPDIR/f.json"
  v() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]]["value"])' "$BATS_TEST_TMPDIR/f.json" "$1"; }
  [ "$(v bugs.count)" = 1 ]
  [ "$(v bug.test_two_devices_refused.line)" = 5 ]
  [ "$(v bug.test_two_devices_refused.reason)" = "doc-1 real bug: -a with -i passes validation" ]
  [ "$(v bug.test_two_devices_refused.entry)" = doc-1 ]
  [ "$(v bug.test_two_devices_refused.rule)" = "app given -a and -i together exits 2." ]
  # The conflict's line, where the code disagrees, beats the entry's source line.
  [ "$(v bug.test_two_devices_refused.code)" = "sut/app/cli.py#L2" ]
  [ "$(v run.sut_url)" = "https://github.com/example/app" ]
}

# testFramer-1mq.14. Run demo-qs-1's fifth bug came from a bead no title
# marked as a real bug, and no page said which one found it.
@test "facts and the page: each bug names the bead whose gate check saw it, with its Findings line" {
  mkdir -p "$R/.framer/logs"
  printf 'xfail: harness/e2e/test_args.py:5 test_two_devices_refused: strict expected failure, pins a real bug\n' \
    > "$R/.framer/logs/gate-framer-unit-args.tests"
  printf '[claude] evidence\nFindings: doc-1 real bug. -a with -i passes, since cli.py:2 checks all three. Pinned by strict xfail.\n' \
    > "$R/.framer/logs/gate-framer-unit-args.notes"
  run python3 "$S/facts.py" "$R" --print
  echo "$output" > "$BATS_TEST_TMPDIR/f.json"
  v() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]]["value"])' "$BATS_TEST_TMPDIR/f.json" "$1"; }
  [ "$(v bug.test_two_devices_refused.bead)" = framer-unit-args ]
  [ "$(v bug.test_two_devices_refused.found)" = "doc-1 real bug. -a with -i passes, since cli.py:2 checks all three. Pinned by strict xfail." ]
  python3 "$S/facts.py" "$R" >/dev/null
  page
  grep -q '<dt>Found by</dt><dd>' "$R/report.html"
  grep -qF 'framer-unit-args' "$R/report.html"
  grep -qF -- '-a with -i passes, since' "$R/report.html"
}

# Run demo-qs-1's shapes (testFramer-own.249): a doc entry sourced in a
# changelog, a pick answered with a sentence after the option, and a char
# entry backed only by a stake.
qs_bugs() {
  printf 'def looks_like_returns(data):\n    return data.max() < 1\n\n\ndef sharpe(r):\n    return r.mean() / r.std()\n' > "$R/sut/app/utils.py"
  printf '# log\n- max_drawdown is scale free\n' > "$R/sut/CHANGELOG.md"
  printf '# Stakes: one per line.\n# comment\nMetrics match their definitions.\nEdge cases never give a huge number.\n' > "$R/.framer/stakes.md"
  cat >> "$R/.framer/expectations.md" <<'EOF'

### doc-5 (rank 2) [claude]
Claim: max_drawdown is the same for scaled prices.
Source: sut/CHANGELOG.md:2

### char-1 (rank 4) [claude]
Claim: sharpe on constant returns gives 8.7e16.
Source: sut/app/utils.py:6

### char-2 (rank 4) [claude]
Claim: greeks on a flat benchmark gives beta -4.8.
Source: sut/CHANGELOG.md:1
EOF
  cat > "$R/.framer/picks.md" <<'EOF'
# Picks

## intent-char-1
Kind: intent
Options: current, nan, ask
If current: tests assert 8.7e16. Risk: locks it in.
If nan: tests assert sharpe returns NaN when std is at rounding level. Risk: fails today.
Rec: nan [claude]
Pick: nan. Sharpe 1994 divides by the std, which is 0. [frank]
EOF
  cat > "$R/harness/e2e/test_qs.py" <<'EOF'
import pytest


@pytest.mark.xfail(strict=True, reason="doc-5 real bug: prices under 1 read as returns")
def test_drawdown_scale():
    assert False


@pytest.mark.xfail(strict=True, reason="char-1 real bug: utils.py:6 divides by noise")
def test_sharpe_constant():
    assert False


@pytest.mark.xfail(strict=True, reason="char-2 stake 2 real bug: finite beta")
def test_greeks_constant():
    assert False
EOF
  mkdir -p "$R/.framer/logs"
  printf 'xfail: harness/e2e/test_qs.py:5 test_drawdown_scale: strict expected failure, pins a real bug\n' > "$R/.framer/logs/gate-framer-e2e-dd.tests"
  printf '[claude] evidence\nFindings: doc-5 real bug. max_drawdown reads prices under 1 as returns (utils.looks_like_returns: max < 1).\n' > "$R/.framer/logs/gate-framer-e2e-dd.notes"
  {
    printf 'harness/e2e/test_qs.py\ttest_drawdown_scale\tstake 1, doc-5\tscaled prices keep -0.5\tdoc-5\tspec\t1\t0\t0\t3\t3\t\t\t\t\texpected failure\t\n'
    printf 'harness/e2e/test_qs.py\ttest_sharpe_constant\tstake 2, pick intent-char-1\tsharpe of constant returns is NaN\tchar-1\tspec\t1\t0\t0\t3\t3\t\t\t\t\texpected failure\t\n'
    printf 'harness/e2e/test_qs.py\ttest_greeks_constant\tstake 2, stake 3\ta flat benchmark gives NaN beta\tchar-2\tcharacterization\t1\t0\t0\t3\t3\t\t\t\t\texpected failure\t\n'
  } >> "$R/harness/trace.tsv"
  python3 "$S/facts.py" "$R" >/dev/null
}

@test "facts: each bug names the rule it holds the code to and a SUT code line, never a doc's (testFramer-own.249)" {
  qs_bugs
  run python3 "$S/facts.py" "$R" --print
  [ "$status" -eq 0 ]
  echo "$output" > "$BATS_TEST_TMPDIR/f.json"
  v() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]]["value"])' "$BATS_TEST_TMPDIR/f.json" "$1"; }
  [ "$(v bugs.count)" = 4 ]
  # The entry's source is a changelog, so the code line comes from the
  # bead's Findings, where module.symbol names the function.
  [ "$(v bug.test_drawdown_scale.rule)" = "max_drawdown is the same for scaled prices." ]
  [ "$(v bug.test_drawdown_scale.code)" = "sut/app/utils.py#L1" ]
  # "nan." picks the nan option, so its If line is the rule, and it took the rec.
  [ "$(v bug.test_sharpe_constant.rule)" = "tests assert sharpe returns NaN when std is at rounding level." ]
  [ "$(v picks.took_rec)" = 1 ]
  # A bare path:line in the reason resolves under sut/.
  [ "$(v bug.test_sharpe_constant.code)" = "sut/app/utils.py#L6" ]
  # A char entry states no rule, so the stake the test names does.
  [ "$(v bug.test_greeks_constant.rule)" = "Edge cases never give a huge number." ]
  [ "$(v bug.test_greeks_constant.stake_line)" = 4 ]
  # No code line anywhere but a changelog: not measured, never the changelog.
  [ "$(v bug.test_greeks_constant.code)" = None ]
  # The page: no card reads Held to not measured, and no double period.
  page
  H="$R/report.html"
  grep -qF 'href="sut/app/utils.py#L1">utils.py:1</a>' "$H"
  grep -qF '>Stake 2</a>, a line the user, who directed the run, typed in stakes.md.' "$H"
  grep -qF '<code>nan. Sharpe 1994 divides by the std, which is 0</code>.' "$H"
  grep -qF '<dt>Code</dt><dd><a href="sut/app/utils.py#L1">utils.py:1</a>' "$H"
  run grep -F '<dt>Code</dt><dd><a href="sut/CHANGELOG.md' "$H"
  [ "$status" -eq 1 ]
  run grep -F '<dt>Held to</dt><dd>not measured' "$H"
  [ "$status" -eq 1 ]
}

@test "facts: with no trace, bugs are not measured, never 0" {
  rm "$R/harness/trace.tsv"
  run python3 "$S/facts.py" "$R" --print
  [[ $output == *'"bugs.count": {'*'"value": null'*'"why": "harness/trace.tsv isn'"'"'t written"'* ]]
}

@test "render: the numbers come from facts, mutation is a range, and empty slots say pending" {
  run page
  echo "$output"
  [ "$status" -eq 0 ]
  H="$R/report.html"
  grep -qF '30.8% → 44.8%' "$H"
  grep -qF '746 of 2419, 30.8%' "$H"
  grep -qF '1603 to 2536 of 6831, 23.5% to 37.1%' "$H"
  grep -qF '+669 to +1602 killed' "$H"
  grep -qF 'The after score is a <abbr title="two numbers, low and high, given when some results aren&#x27;t known yet.">range</abbr>' "$H"
  grep -qF 'at commit <a href="https://github.com/example/app/tree/66e0161d5388">' "$H"
  grep -qF 'Not written yet: the docs agent hasn' "$H"
  [[ $output == *"REPORT slot '/bottom-line': no record"* ]]
  # The bug card links its test line and the SUT line, and quotes the rule and the mark.
  grep -qF 'href="harness/e2e/test_args.py#L5">test_args.py:5</a>' "$H"
  grep -qF 'href="sut/app/cli.py#L2">cli.py:2</a>' "$H"
  grep -qF 'app given -a and -i together exits 2.' "$H"
  grep -qF '<q>doc-1 real bug: -a with -i passes validation</q>' "$H"
  # The gate counts come from gate-log.md.
  grep -qE '<td>Merged on their (<abbr [^>]*>)?checks alone(</abbr>)?</td><td>1</td>' "$H"
}

@test "render: with Explore's code map, the bug card's code and test lines open the code view (testFramer-1mq.13)" {
  mkdir -p "$R/.framer/viewer/explore"
  touch "$R/.framer/viewer/index.html"
  cat > "$R/.framer/viewer/explore/tree.json" <<'EOF'
{"project": {"groups": [{"files": [{"path": "sut/app/cli.py", "key": "cli.py"}]}]}, "tests": [],
 "code": {"sut/app/cli.py": {"kind": "sut", "lines": 3, "functions": [["parse", 1, 3]]},
          "harness/e2e/test_args.py": {"kind": "harness", "lines": 10, "functions": [["test_two_devices_refused", 4, 6]]}}}
EOF
  page
  H="$R/report.html"
  grep -qF '<dt>Code</dt><dd><a href=".framer/viewer/index.html#explore/code/sut/app/cli.py/L2">cli.py:2</a>' "$H"
  grep -qF '<dt>Test</dt><dd><a href=".framer/viewer/index.html#explore/code/harness/e2e/test_args.py/L5">test_args.py:5</a>' "$H"
}

@test "render: self-contained, no script, font or outside load, light and dark" {
  page
  H="$R/report.html"
  ! grep -qiE '<script|<link |@import|url\(' "$H"
  # Same-origin script only, for the export's guided tour (testFramer-9hl). The page loads none itself.
  grep -qF "default-src 'none'; script-src 'self'; style-src 'unsafe-inline'" "$H"
  grep -qF 'prefers-color-scheme:dark' "$H"
  grep -qF 'name="viewport"' "$H"
}

# testFramer-1mq.12 [frank 2026-12-08]: a reader new to the project never feels lost on the shared page.
@test "render: each term is defined where it first appears and again in Words used on this page" {
  page
  H="$R/report.html"
  grep -qF '<h2>Words used on this page</h2>' "$H"
  grep -qF '<dt>mutant</dt><dd>a copy of the code with one small planted change' "$H"
  # The page has no script, so the first use is an abbr with a title, and only the first.
  [ "$(grep -o '<abbr title="a copy of the code with one small planted change[^"]*">' "$H" | wc -l)" -eq 1 ]
  ! grep -qE '<a [^>]*>[^<]*<abbr' "$H"
  # The check passes jargon only when the page defines it.
  run python3 "$S/report.py" check "$R"
  ! [[ $output == *"REPORT jargon"* ]]
}

@test "render: a missing fact reads not measured" {
  python3 - "$R/.framer/docs/facts.json" <<'EOF'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
for k in [k for k in d if k.startswith("gain.branches.")]:
    del d[k]
d["gain.mutants.state"]["value"] = None
json.dump(d, open(p, "w"))
EOF
  page
  grep -qF '<td>Branches covered</td><td>not measured</td>' "$R/report.html"
  grep -qF '<div class="k">Mutants killed</div><div class="v">not measured</div>' "$R/report.html"
}

@test "prose: REPORT records follow the docs' rules, go stale with their facts, and check fails until fixed" {
  run P write "$R" REPORT --id bl --slot /bottom-line --text "Line coverage rose to 44.8%." --claim "gt gain.lines.after_pct than gain.lines.before_pct"
  [ "$status" -eq 1 ]
  [[ $output == *"the number '44.8%' is typed"* ]]
  P write "$R" REPORT --id bl --slot /bottom-line --text "Line coverage rose to {gain.lines.after_pct} and {bugs.count} test records a bug." \
    --claim "gt gain.lines.after_pct than gain.lines.before_pct" --claim "nonzero bugs.count"
  P write "$R" REPORT --id gr --slot "Measured gain/read" --text "Most of it is {gain.module.android_handler.label}." \
    --claim "most gain.module.android_handler.gain of gain.lines.delta"
  P write "$R" REPORT --id bg --slot "Bugs found/lead" --text "The bug is in argument checks." --claim "nonzero bugs.count"
  P write "$R" REPORT --id hb --slot "How it was built/lead" --text "A person answered what recon couldn't settle."
  run python3 "$S/report.py" check "$R"
  echo "$output"
  [ "$status" -eq 0 ]
  page
  sed 's/<abbr [^>]*>//g; s/<\/abbr>//g' "$R/report.html" | grep -qF 'Line coverage rose to 44.8% and 1 test records a bug.'
  # A fact moves under the record: the page marks it and the check fails.
  python3 - "$R/.framer/docs/facts.json" <<'EOF'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
d["gain.lines.after_pct"]["value"] = 50.0
json.dump(d, open(p, "w"))
EOF
  page
  grep -qF 'class="stale">Stale: gain.lines.after_pct was 44.8, now 50.0.' "$R/report.html"
  run python3 "$S/report.py" check "$R"
  [ "$status" -eq 1 ]
  [[ $output == *"REPORT prose bl: Stale"* ]]
}

# testFramer-own.265: run demo-qs-2 pinned utils.py's fall-through on 'M'
# with 3 strict xfails citing lines 547 and 548, and the page said 4 bugs for 2.
@test "facts: strict xfails whose code lines share a function count as one bug, and the page groups them" {
  cat >> "$R/harness/e2e/test_args.py" <<'EOF'


@pytest.mark.xfail(strict=True, reason="doc-1 real bug: sut/app/cli.py:3 never raises for -a -i")
def test_two_devices_raise(run_cli):
    assert run_cli(["-a", "-i"]).exit_code == 2
EOF
  printf 'harness/e2e/test_args.py\ttest_two_devices_raise\tdoc-1\tapp -a -i raises\tdoc-1\tspec\t10\t2\t1\t3\t3\t2\t9\t2\t1\texpected failure\t\n' >> "$R/harness/trace.tsv"
  run python3 "$S/facts.py" "$R" --print
  [ "$status" -eq 0 ]
  echo "$output" > "$BATS_TEST_TMPDIR/f.json"
  v() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]]["value"])' "$BATS_TEST_TMPDIR/f.json" "$1"; }
  [ "$(v bugs.count)" = 1 ]
  [ "$(v bugs.pins)" = 2 ]
  [ "$(v bug.test_two_devices_raise.cause)" = "sut/app/cli.py::parse" ]
  [ "$(v bug.test_two_devices_refused.cause)" = "sut/app/cli.py::parse" ]
  python3 "$S/facts.py" "$R" >/dev/null
  page
  grep -qF '<p>1 bug, pinned by 2 harness tests. Each test fails' "$R/report.html"
  grep -qF '<h3>One bug in <code>parse</code> in cli.py, held by the 2 tests below</h3>' "$R/report.html"
  run python3 "$S/report.py" check "$R"
  [[ $output != *"REPORT count"* ]]
}

# Run demo-qs-2's page said "not described in the layout" for 20 probe-driven tests.
@test "render: a probe driver has its meaning on the page" {
  printf 'harness/e2e/test_args.py\ttest_probe_one\tprobe sut/app/cli.py:parse:2:5:arm:F\tparse refuses\t\tspec\t1\t0\t0\t3\t3\t\t\t\t\tkeep\t\n' >> "$R/harness/trace.tsv"
  python3 "$S/facts.py" "$R" >/dev/null
  page
  grep -qF '<code>probe</code>' "$R/report.html"
  grep -qF 'found by forcing it the other way' "$R/report.html"
  run grep -F 'not described in the layout' "$R/report.html"
  [ "$status" -eq 1 ]
}

# testFramer-9hl: the export's guided tour points at blocks and cites facts that don't nest.
@test "facts: the tour features the first bug a person's answer drove, else the first bug" {
  v() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]]["value"])' "$R/.framer/docs/facts.json" "$1"; }
  [ "$(v tour.bug)" = "harness/e2e/test_args.py::test_two_devices_refused" ]
  [ "$(v tour.bug.expects)" = "app -a -i exits 2" ]
  [ "$(v tour.bug.code)" = "sut/app/cli.py#L2" ]
  [ "$(v tour.bug.code_at)" = "sut/app/cli.py/L2" ]
  # Each test counts once per kind of entry its oracle cites.
  [ "$(v trace.oracle.doc)" = 2 ]
  [ "$(v trace.oracle.char)" = 0 ]
  [ "$(v trace.oracle.pick)" = 0 ]
  qs_bugs
  [ "$(v tour.bug)" = "harness/e2e/test_qs.py::test_sharpe_constant" ]
  [ "$(v tour.bug.expects)" = "sharpe of constant returns is NaN" ]
  [ "$(v tour.bug.code_at)" = "sut/app/utils.py/L6" ]
  [ "$(v trace.oracle.char)" = 2 ]
  [ "$(v trace.oracle.pick)" = 1 ]
}

@test "facts: with no bug the tour's bug facts are null with a reason, never a guess" {
  sed -i 's/\texpected failure\t/\tkeep\t/' "$R/harness/trace.tsv"
  python3 "$S/facts.py" "$R" >/dev/null
  f() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1]))[sys.argv[2]]; print(d["value"], d.get("why"))' "$R/.framer/docs/facts.json" "$1"; }
  [ "$(f tour.bug)" = "None no test pins a bug" ]
  [ "$(f tour.bug.code_at)" = "None no test pins a bug" ]
}

@test "facts: the tour's checked decisions are the ones the page's headline counts" {
  run env S="$S" python3 - "$R" <<'PY'
import os, sys
sys.path.insert(0, os.environ["S"])
import facts
F = facts.Facts(sys.argv[1])
for base, n in (("checked", 10), ("checked.area.core", 4)):
    for k in ("before_deliberate_pct", "after_deliberate_pct", "before.deliberate", "before.incidental",
              "before.reached", "after.deliberate", "after.incidental", "after.reached"):
        F.put(f"{base}.{k}", n, "checked.tsv")
F.put("checked.areas", ["core"], "checked.tsv")
F.put("bugs.tests", [], "trace.tsv")
facts.tour_facts(F)
print(F.out["tour.checked.after_deliberate_pct"]["value"])
F.put("checked.areas", ["core", "plot"], "checked.tsv")
facts.tour_facts(F)
print(F.out["tour.checked.after_deliberate_pct"]["value"])
PY
  echo "$output"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = 10 ]
  [ "${lines[1]}" = 4 ]
}

# The user, 2026-12-09: the page read as a narrow column a third of a wide screen, 81 KB with no navigation.
@test "render: a side nav links each named section by its id, and the page spreads on a wide screen" {
  page
  H="$R/report.html"
  run python3 - "$H" <<'PY'
import re, sys
t = open(sys.argv[1]).read()
nav = re.search(r'<nav class="toc" aria-label="Sections">(.*?)</nav>', t, re.S).group(1)
links = re.findall(r'<li><a href="#([^"]+)">([^<]+)</a></li>', nav)
secs = re.findall(r'<section id="([^"]+)"><h2>([^<]+)</h2>', t)
print(links == secs, len(links))
PY
  echo "$output"
  [ "$output" = "True 7" ]
  # The tour's start button goes in the nav. With JS off the slot stays hidden.
  grep -qF '<p class="toc-tour" data-tour-start hidden></p>' "$H"
  grep -qF '.layout{display:grid;grid-template-columns:13rem minmax(0,68rem)' "$H"
  grep -qF 'main p,main li,.gloss,.caveat{max-width:70ch}' "$H"
  grep -qF '.toc{position:sticky;top:0' "$H"
  grep -qF '@media (max-width:60rem){.layout{display:block' "$H"
  ! grep -qF 'main{max-width:46rem' "$H"
}

@test "render: each block carries data-block, its table or section/slot name, for a tour stop" {
  page
  H="$R/report.html"
  grep -qF '<div data-block="headline"><p class="lede">' "$H"
  grep -qF '<div data-block="key_numbers"><div class="tiles">' "$H"
  grep -qF '<div data-block="gain">' "$H"
  grep -qF '<div data-block="bugs-found/lead"><p class="pending">' "$H"
  grep -qF '<div data-block="glossary">' "$H"
  grep -qF '<div data-block="sources">' "$H"
}
