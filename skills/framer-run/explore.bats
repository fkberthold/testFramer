#!/usr/bin/env bats
# Tests for explore.py, which writes the viewer's Explore tree from a run's
# measured files (testFramer-own.154: tree.json plus a chunk per group). A fixture run grows through three points: recon final
# (before only), mid-build (merged tests, nothing measured on them) and wrap
# (gain, trace and kills). What isn't measured yet must read as not measured,
# never as 0.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  X="$BATS_TEST_DIRNAME/explore.py"
  R="$BATS_TEST_TMPDIR/run"
  OUT="$R/.framer/viewer/explore/tree.json"
  CHECK="$BATS_TEST_DIRNAME/tree/check.py"
}

# make_run recon|build|wrap: the files a run holds at that point.
make_run() {
  python3 - "$R" "$1" <<'PY'
import json, os, subprocess, sys
root, phase = sys.argv[1], sys.argv[2]
def w(p, text):
    p = os.path.join(root, p)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, "w").write(text)
HOSTILE = '<img src=x onerror="window.__pwned=1">'
w("sut/pkg/orders.py", 'def order(n):\n    if n > 5:\n        return "refused ' + HOSTILE + '"\n    return "ok"\n\n\ndef total(a, b):\n    return a + b\n')
w("sut/pkg/util.py", "X = 1\n")
w("sut/other/util.py", "Y = 2\n")
def cov(files, when):
    return json.dumps({"meta": {"timestamp": when}, "files": {
        k: {"executed_lines": ex, "missing_lines": miss, "missing_branches": mb,
            "summary": {"num_statements": len(ex) + len(miss), "covered_lines": len(ex), "num_branches": 2,
                        "covered_branches": 2 - len(mb)}} for k, (ex, miss, mb) in files.items()},
        "totals": {}})
w(".framer/progress.json", json.dumps({"stage": phase}))
w(".framer/logs/coverage/coverage.json", cov({"pkg/orders.py": ([1, 2, 3, 7], [4, 8], [[2, 4]]),
                                             "pkg/util.py": ([1], [], []), "other/util.py": ([], [1], [])},
                                            "2026-12-04T10:00:00"))
w(".framer/gain/mutants-before.tsv",
  "# id\tfile\tline\tstatus\tmutation\tkind\n"
  "m1\tsut/pkg/orders.py\t2\tsurvived\tif n >= 5:\tboundary\n"
  "m2\tsut/pkg/orders.py\t8\tno-tests\treturn a - b\tarith\n"
  "m3\tsut/pkg/orders.py\t3\tsurvived\treturn \"XX" + HOSTILE + "\"\tstring\n")
w(".framer/gain/survivors-before.tsv",
  "# id\tfile\tline\tchange\tclass\tequivalent\twhy\n"
  "m1\tsut/pkg/orders.py\t2\tif n >= 5:\tbehavior\tno\tboundary change the tests run but don't check\n"
  "m3\tsut/pkg/orders.py\t3\treturn \"XX\"\twording-only\tno\tchanges only report text the docs don't give\n")
w(".framer/expectations.md",
  "# Expectations\n\n    ### doc-12 (rank 2) [claude]\n    Claim: template example\n\n"
  "### doc-1 (rank 2) [claude]\nClaim: an order over 5 is refused " + HOSTILE + "\nSource: sut/README.md:3\n"
  "Layer: unit\nArea: sut/pkg/orders.py\nStake: stake 1, area 1\nConfidence: high, two sources agree\n\n"
  "### doc-2 (rank 2) [claude]\nClaim: total adds\nSource: sut/README.md:5\nLayer: unit\n"
  "Area: sut/pkg/orders.py\nConfidence: medium, the docs say so\n")
w(".framer/stakes.md", "# Frank's stakes\n\nNo order over 5 ever ships " + HOSTILE + "\n")
w(".framer/recon/stakes.md", "STATUS: done\nUPDATED: 10:00\nLINE: STAKES: [frank] no big orders\n"
  "RISK: sut/pkg/orders.py\n---\n1. Orders. sut/pkg/orders.py takes the order. Breaks: big orders ship.\n")
w(".framer/RECON.md", "# Recon\n\n| **Found** | `orders.py` | 57.1% | x |\n")
if phase == "recon":
    sys.exit(0)
test_src = ('def test_big_order_is_refused():\n    """Driver: stake 1, doc-1\n    Proves: 6 is refused ' + HOSTILE +
            '\n    Oracle: doc-1\n    Kind: spec\n    """\n    from pkg.orders import order\n'
            '    assert order(6).startswith("refused")\n\n\n'
            'def test_total():\n    """Driver: doc-2\n    Proves: 1 + 2 is 3\n    Oracle: doc-2\n    Kind: spec\n    """\n'
            '    from pkg.orders import total\n    assert total(1, 2) == 3\n')
w("harness/unit/test_orders.py", test_src)
subprocess.run(["git", "init", "-q", "-b", "main", root], check=True)
subprocess.run(["git", "-C", root, "add", "harness", "sut"], check=True)
subprocess.run(["git", "-C", root, "commit", "-qm", "merge"], check=True)
if phase == "build":
    sys.exit(0)
w(".framer/logs/gain/coverage.json", cov({"pkg/orders.py": ([1, 2, 3, 7, 8], [4], [[2, 4]])}, "2026-12-04T11:00:00"))
w(".framer/logs/gain/combined.json", cov({"pkg/orders.py": ([1, 2, 3, 7, 8], [4], [[2, 4]]),
                                         "pkg/util.py": ([1], [], []), "other/util.py": ([], [1], [])},
                                        "2026-12-04T11:01:00"))
for n, (t, ex) in enumerate([("test_big_order_is_refused", [1, 2, 3]), ("test_total", [1, 7, 8])], 1):
    w(".framer/logs/trace/covers/%d.id" % n, "harness/unit/test_orders.py::%s\n" % t)
    w(".framer/logs/trace/covers/%d.json" % n, cov({"pkg/orders.py": (ex, [], [])}, "2026-12-04T11:02:00"))
w(".framer/logs/trace/reruns.tsv", "classname\tname\truns\tpassed\txfail\n"
  "test_orders\ttest_big_order_is_refused\t3\t3\t0\ntest_orders\ttest_total\t3\t2\t0\n")
w(".framer/gain/mutants-harness.tsv", "m1\tsut/pkg/orders.py\t2\tsurvived\tif n >= 5:\tboundary\n"
  "m2\tsut/pkg/orders.py\t8\tkilled\treturn a - b\tarith\n")
w(".framer/gain/mutants-after.tsv", "m1\tsut/pkg/orders.py\t2\tsurvived\tif n >= 5:\tboundary\n"
  "m2\tsut/pkg/orders.py\t8\tkilled\treturn a - b\tarith\n"
  "m3\tsut/pkg/orders.py\t3\tsurvived\treturn \"XX\"\tstring\n")
w(".framer/gain/survivors-after.tsv", "# id\tfile\tline\tchange\tclass\tequivalent\twhy\n"
  "m1\tsut/pkg/orders.py\t2\tif n >= 5:\tbehavior\tno\tboundary change the tests run but don't check\n")
w("harness/trace.tsv", "\t".join(["file", "test", "driver", "proves", "oracle", "kind", "lines", "branches", "only",
                                  "reruns_passed", "reruns_run", "kills", "kills_run", "killed"]) + "\n"
  "harness/unit/test_orders.py\ttest_big_order_is_refused\tstake 1, doc-1\t6 is refused " + HOSTILE +
  "\tdoc-1\tspec\t3\t1\t2\t3\t3\t0\t1\t\n"
  "harness/unit/test_orders.py\ttest_total\tdoc-2\t1 + 2 is 3\tdoc-2\tspec\t3\t0\t2\t2\t3\t1\t1\tm2\n")
w(".framer/PRESENT.md", "# Present\n\n| **Found** | `orders.py` | 57.1%, 71.4% |\n")
PY
}

j() { jq -r "$@" "$OUT"; }
# f <file> <filter>: the filter on that file's node in its group's chunk.
f() {
  local c
  c=$(jq -r --arg p "$1" '.project.groups[] | select(any(.files[]; .path == $p)) | .chunk' "$OUT")
  jq -r --arg p "$1" ".files[] | select(.path == \$p) | $2" "$(dirname "$OUT")/$c"
}
# m <id> <filter>: the filter on one mutant, wherever its file's chunk is.
m() {
  local c
  for c in $(jq -r '.project.groups[].chunk' "$OUT"); do
    jq -r --arg id "$1" ".files[].mutants[] | select(.id == \$id) | $2" "$(dirname "$OUT")/$c"
  done
}

@test "usage: no root, or a root with no .framer, exits 2" {
  run python3 "$X"
  [ "$status" -eq 2 ]
  mkdir -p "$R"
  run python3 "$X" "$R"
  [ "$status" -eq 2 ]
  [[ $output == *"has no .framer"* ]]
}

@test "recon final: before only, and the rest reads as not measured" {
  make_run recon
  run python3 "$X" "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"not yet: harness, after"* ]]
  [ -f "$OUT" ] && [ ! -e "$OUT.tmp" ]
  [ "$(j .measured.before)" = true ]
  for k in harness after covers reruns kills trace mutants_after survivors_after; do
    echo "$k"; [ "$(j ".measured.$k")" = false ]
  done
  [ "$(j .project.totals.lines.after)" = null ]
  [ "$(j -c .project.totals.lines.before)" = "[5,8]" ]
  [ "$(f sut/pkg/orders.py '.coverage.before.branches["2"].missed[0]')" = 4 ]
  [ "$(f sut/pkg/orders.py .coverage.after)" = null ]
  python3 "$CHECK" "$OUT"
  [ "$(j '.tests | length')" = 0 ]
  [ "$(j .stage)" = recon ]
}

@test "recon final: mutants keep their recorded lines and survivors their triage class" {
  make_run recon
  python3 "$X" "$R" >/dev/null
  [ "$(f sut/pkg/orders.py '.mutants | map(.id) | join(",")')" = m1,m3,m2 ]
  [ "$(m m1 .line)" = 2 ]
  [ "$(m m1 .operator)" = boundary ]
  [ "$(m m1 .class.before)" = behavior ]
  [ "$(m m3 .class.before)" = wording-only ]
  [ "$(m m3 .triage.before.why)" = "changes only report text the docs don't give" ]
  [ "$(m m2 .triage.before)" = null ]
  [ "$(m m1 .outcome.after)" = null ]
}

@test "stakes: Frank's lines are stake n, recon's areas are area n, and entries carry their Stake ids" {
  make_run recon
  python3 "$X" "$R" >/dev/null
  [ "$(j '.stakes.user[0].id')" = "stake 1" ]
  [ "$(j '.stakes.areas[0].id')" = "area 1" ]
  [ "$(j '.stakes.areas[0].files[0]')" = sut/pkg/orders.py ]
  [ "$(j '.stakes.risk[0]')" = sut/pkg/orders.py ]
  [ "$(j '.expectations | map(.id) | join(",")')" = doc-1,doc-2 ]
  [ "$(j '.expectations[0].stakes | join(",")')" = "stake 1,area 1" ]
  [ "$(j '.expectations[1].stakes | length')" = 0 ]
}

@test "files: a basename two files share keys by path, and doc rows that name a file are kept" {
  make_run recon
  python3 "$X" "$R" >/dev/null
  [ "$(f sut/pkg/orders.py .key)" = orders.py ]
  [ "$(f sut/pkg/util.py .key)" = sut/pkg/util.py ]
  [ "$(f sut/pkg/orders.py '.mentions[0].doc')" = RECON ]
  [ "$(f sut/pkg/orders.py '.mentions[0].line')" = 3 ]
}

@test "hostile text stays as data, the page escapes it" {
  make_run recon
  python3 "$X" "$R" >/dev/null
  grep -qF 'onerror=\"window.__pwned=1\"' "$OUT"
  [[ $(j '.expectations[0].claim') == *'<img src=x onerror="window.__pwned=1">' ]]
  [[ $(f sut/pkg/orders.py .source) == *'<img src=x'* ]]
}

@test "mid-build: merged tests come from their provenance, with nothing measured on them" {
  make_run build
  python3 "$X" "$R" >/dev/null
  [ "$(j '.tests | length')" = 2 ]
  [ "$(j '.tests[0].name')" = test_big_order_is_refused ]
  [ "$(j '.tests[0].key')" = test_big_order_is_refused ]
  [ "$(j '.tests[0].entries | join(",")')" = doc-1 ]
  [ "$(j '.tests[0].stakes | join(",")')" = "stake 1" ]
  [ "$(j '.tests[0].def | join(",")')" = 1,8 ]
  for k in counts reruns kills footprint; do
    echo "$k"; [ "$(j ".tests[0].$k")" = null ]
  done
  [ "$(j .measured.trace)" = false ]
  [ "$(j '.harness_src["harness/unit/test_orders.py"] | length > 0')" = true ]
}

@test "wrap: after, footprints, reruns, per-test kills and the after triage" {
  make_run wrap
  python3 "$X" "$R" >/dev/null
  for k in before harness after covers reruns kills trace mutants_after survivors_after; do
    echo "$k"; [ "$(j ".measured.$k")" = true ]
  done
  [ "$(j -c .project.totals.lines.after)" = "[6,8]" ]
  [ "$(j .reports.after.derived)" = null ]
  [ "$(f sut/pkg/orders.py '.covers.test_total | join(",")')" = 1,7,8 ]
  [ "$(j -c '.tests[1].footprint["sut/pkg/orders.py"]')" = '{"lines":3,"load":1,"beyond":2,"only":2}' ]
  [ "$(f sut/pkg/orders.py '.load | join(",")')" = 1 ]
  [ "$(j '.tests[1].kills.killed | join(",")')" = m2 ]
  [ "$(j '.tests[1].kills.run')" = 1 ]
  [ "$(j '.tests[0].kills.kills')" = 0 ]
  [ "$(m m2 '.killers | join(",")')" = harness/unit/test_orders.py::test_total ]
  [ "$(m m2 .outcome.after)" = killed ]
  [ "$(m m1 .class.after)" = behavior ]
  [ "$(j '.tests[1].reruns.passed')" = 2 ]
  [ "$(j '.tests[1].reruns.cases[0].runs')" = 3 ]
  [ "$(f sut/pkg/orders.py '.mentions | map(.doc) | join(",")')" = RECON,PRESENT ]
  python3 "$CHECK" "$OUT"
}

@test "wrap: with no combined report, after is the union of before and the harness alone" {
  make_run wrap
  rm "$R/.framer/logs/gain/combined.json"
  python3 "$X" "$R" >/dev/null
  [ "$(j .reports.after.derived)" = "union of before and harness alone" ]
  [ "$(f sut/pkg/orders.py '.coverage.after.lines.hit | join(",")')" = 1,2,3,7,8 ]
  [ "$(f sut/pkg/orders.py '.coverage.after.lines.miss | join(",")')" = 4 ]
  python3 "$CHECK" "$OUT"
}

@test "lcov reports and cov2tsv rows both read" {
  make_run recon
  rm "$R/.framer/logs/coverage/coverage.json"
  printf 'SF:%s\nDA:1,1\nDA:2,0\nBRDA:1,0,0,1\nBRDA:1,0,1,-\nend_of_record\n' "$R/sut/pkg/orders.py" > "$R/.framer/logs/coverage/lcov.info"
  python3 "$X" "$R" >/dev/null
  [ "$(f sut/pkg/orders.py '.coverage.before.lines.hit | join(",")')" = 1 ]
  [ "$(f sut/pkg/orders.py '.coverage.before.branches["1"] | tojson')" = '{"covered":1,"total":2}' ]
  [ "$(j .reports.before.format)" = lcov ]
  rm "$R/.framer/logs/coverage/lcov.info"
  printf 'sut/pkg/orders.py\t4\t6\t4,8\t1\t2\t2>4\n' > "$R/.framer/gain/before.tsv"
  python3 "$X" "$R" >/dev/null
  [ "$(j '.reports.before.lines')" = false ]
  [ "$(f sut/pkg/orders.py '.coverage.before.lines.miss | join(",")')" = 4,8 ]
  [ "$(f sut/pkg/orders.py '.coverage.before.lines.hit')" = null ]
  python3 "$CHECK" "$OUT"
}

# Run 10's harness.tsv named files by absolute path, before.tsv by sut/....
# Explore must join them as one file (testFramer-own.182).
@test "cov2tsv rows in absolute and sut/ forms join as one file, and a file listed twice is skipped loudly" {
  make_run recon
  rm "$R/.framer/logs/coverage/coverage.json"
  printf 'sut/pkg/orders.py\t4\t6\t4,8\n' > "$R/.framer/gain/before.tsv"
  printf '%s/sut/pkg/orders.py\t5\t6\t8\n' "$R" > "$R/.framer/gain/harness.tsv"
  python3 "$X" "$R" >/dev/null
  [ "$(j '[.project.groups[].files[].path | select(endswith("orders.py"))] | length')" = 1 ]
  [ "$(f sut/pkg/orders.py '.coverage.harness.lines.miss | join(",")')" = 8 ]
  printf 'sut/pkg/orders.py\t5\t6\t8\n%s/sut/pkg/orders.py\t5\t6\t8\n' "$R" > "$R/.framer/gain/harness.tsv"
  run python3 "$X" "$R"
  [[ $output == *"harness.tsv lists sut/pkg/orders.py twice"* ]]
  [ "$(f sut/pkg/orders.py '.coverage.harness')" = null ]
}

@test "it never runs the harness or a coverage tool" {
  make_run wrap
  printf '#!/bin/sh\ntouch "%s/ran"\n' "$R" > "$R/harness/run"
  chmod +x "$R/harness/run"
  python3 "$X" "$R" >/dev/null
  [ ! -e "$R/ran" ]
  ! grep -qE 'subprocess|os\.system|popen' "$X"
}

@test "an out path, and a rerun replaces the file whole" {
  make_run recon
  python3 "$X" "$R" "$BATS_TEST_TMPDIR/d.json" >/dev/null
  [ "$(jq -r .schema "$BATS_TEST_TMPDIR/d.json")" = explore-tree/1 ]
  python3 "$CHECK" "$BATS_TEST_TMPDIR/d.json"
  python3 "$X" "$R" >/dev/null
  make_run build
  python3 "$X" "$R" >/dev/null
  [ "$(j '.tests | length')" = 2 ]
  [ ! -e "$OUT.tmp" ]
}

# testFramer-own.128 phase b: a change note per merge, from files the merge
# already left. A merge writes no coverage, so after stays not measured.
merge_files() {
  mkdir -p "$R/.framer/briefs" "$R/.framer/gain"
  printf '# Gate log\n\n## T+12 auto framer-unit-orders\n\nMerge: `abc1234`, Big orders are refused\nread_depth: auto\n\n## T+14 stop framer-cap-entry\n\n## T+20 live framer-cap-entry\n\nMerge: `def5678`, Capability: entry\n' > "$R/.framer/gate-log.md"
  printf '# Brief: framer-unit-orders\nProves: 6 is refused <img src=x onerror=1>\nOracle: doc-1\nBreak: sut/pkg/orders.py:2 set the limit to 50\nFails: test_big_order_is_refused\nMessage: x\n' > "$R/.framer/briefs/framer-unit-orders.md"
  printf '# Brief: framer-cap-entry\nProves: the runner runs\nOracle: none, capability\nBreak: harness/run:3 exit 1\nFails: test_entry\n' > "$R/.framer/briefs/framer-cap-entry.md"
  printf '# mutant\tfile\tbead\ttest\tminute\tresult\nm1\tsut/pkg/orders.py\tframer-unit-orders\tharness/unit/test_orders.py::test_big_order_is_refused\t12\tkilled\nm3\tsut/pkg/orders.py\tframer-unit-orders\t-\t12\tsurvived\nm9\tsut/pkg/util.py\tframer-other\tx\t9\tkilled\n' > "$R/.framer/gain/survivor-kills.tsv"
}

@test "notes: each merge gets a note with its test, its kills and its module's coverage" {
  make_run build
  merge_files
  python3 "$X" "$R" >/dev/null
  [ "$(j '.notes | length')" = 2 ]
  [ "$(j '.measured.notes')" = true ]
  [ "$(j '.notes[0] | [.id, .t, .event, .sha, .title] | join(",")')" = "framer-unit-orders,12,auto,abc1234,Big orders are refused" ]
  [ "$(j '.notes[0].test')" = test_big_order_is_refused ]
  [ "$(j '.notes[0].proves')" = '6 is refused <img src=x onerror=1>' ]
  [ "$(j '.notes[0].killed | join(",")')" = m1 ]
  [ "$(j '.notes[0].survived | join(",")')" = m3 ]
  [ "$(j '.notes[0].module')" = sut/pkg/orders.py ]
  [ "$(j '.notes[0].coverage.before')" = 4 ]
  [ "$(j '.notes[0].coverage.stmts')" = 6 ]
  [ "$(j '.notes[0].coverage.after')" = null ]
  # A capability's break is in the harness, so it touches no SUT module, and
  # no kill check ran for it.
  [ "$(j '.notes[1] | [.id, .event, .module, .kills_run] | map(tostring) | join(",")')" = "framer-cap-entry,live,null,false" ]
}

@test "notes: at wrap the module's coverage after is the measured one" {
  make_run wrap
  merge_files
  python3 "$X" "$R" >/dev/null
  [ "$(j '.notes[0].coverage | [.before, .after, .stmts] | join(",")')" = "4,5,6" ]
}

@test "notes: no gate log, no notes, and not measured" {
  make_run build
  python3 "$X" "$R" >/dev/null
  [ "$(j '.notes | length')" = 0 ]
  [ "$(j '.measured.notes')" = false ]
}

# testFramer-own.154: the tree's levels, its chunks and its connectors.

@test "tree: python files group by package, each group in its own chunk, totals at every level" {
  make_run wrap
  python3 "$X" "$R" >/dev/null
  python3 "$CHECK" "$OUT"
  [ "$(j '[.project.groups[] | [.id, .kind, .lang] | join(":")] | join(",")')" = "other:package:python,pkg:package:python" ]
  [ "$(j '.project.groups[] | select(.id == "pkg") | .files | map(.key) | join(",")')" = orders.py,sut/pkg/util.py ]
  [ "$(j -c '.project.groups[] | select(.id == "pkg") | .totals.lines')" = '{"before":[5,7],"harness":[5,6],"after":[6,7]}' ]
  [ "$(j -c '.project.groups[] | select(.id == "other") | .totals.lines.after')" = "[0,1]" ]
  # The index carries no source, lines or mutants. Those wait in the chunk.
  ! jq -e '.project.groups[].files[] | has("source") or has("mutants") or has("coverage")' "$OUT" >/dev/null
  [ "$(ls "$R/.framer/viewer/explore/groups" | wc -l)" -eq 2 ]
  [ "$(f sut/other/util.py .source)" = "Y = 2" ]
}

@test "tree: mutant counts split survivors by class, so the page can hide wording-only and equivalent" {
  make_run wrap
  python3 "$X" "$R" >/dev/null
  [ "$(j -c '.project.totals.mutants.before')" = '{"total":3,"killed":0,"survived":2,"no_tests":1,"other":0,"left_out":1,"survived_by_class":{"behavior":1,"wording-only":1}}' ]
  # m3 is left out as wording-only, so it keeps that class after too, where
  # no triage ran on it (testFramer-1mq.5).
  [ "$(j -c '.project.totals.mutants.after.survived_by_class')" = '{"behavior":1,"wording-only":1}' ]
  # A survivor triage calls likely equivalent counts as equivalent.
  sed -i 's/^m1\(.*\)\tbehavior\tno\t/m1\1\tbehavior\tlikely\t/' "$R/.framer/gain/survivors-after.tsv"
  python3 "$X" "$R" >/dev/null
  [ "$(m m1 .class.after)" = equivalent ]
  [ "$(m m1 .triage.after.class)" = behavior ]
  [ "$(j -c '.project.totals.mutants.after.survived_by_class')" = '{"equivalent":1,"wording-only":1}' ]
}

# testFramer-7qn: run 12 showed no-tests on lines three harness tests run.
# Their result came before a later merge reached them, so it's unknown.
@test "tree: a live mutant whose last result predates a later merge reaching it reads stale, not survived" {
  make_run wrap
  I="$R/.framer/logs/mutation/inc"
  mkdir -p "$I" "$R/.framer/logs/mutation/before"
  : > "$I/tool.env"
  printf 'm1\nm2\nm3\n' > "$R/.framer/logs/mutation/before/ran.txt"
  # m1 last ran at merge 1, and merge 2 reached every mutant.
  printf 'm1\tsut/pkg/orders.py\t2\tsurvived\tx\tboundary\t1\n' > "$I/state.tsv"
  printf '1\tabc\tframer-unit-a\t100\tsut/pkg/orders.py\n2\tdef\tframer-unit-b\t200\t*\n' > "$I/merges.tsv"
  python3 "$X" "$R" >/dev/null
  [ "$(m m1 .outcome.after)" = stale ]
  [ "$(m m1 .outcome.harness)" = stale ]
  [ "$(m m2 .outcome.after)" = killed ]
  [ "$(j -c '.project.totals.mutants.after.other')" = 1 ]
  python3 "$CHECK" "$OUT"
  # With no per-merge copy nothing is stale.
  rm "$I/tool.env"
  python3 "$X" "$R" >/dev/null
  [ "$(m m1 .outcome.after)" = survived ]
}

@test "tree: functions come from the report, with line counts before and after" {
  make_run wrap
  rm "$R/.framer/logs/coverage/coverage.json" "$R/.framer/logs/gain/combined.json" "$R/.framer/logs/gain/coverage.json"
  printf 'SF:pkg/orders.py\nFN:1,order\nFN:7,total\nDA:1,1\nDA:2,1\nDA:3,0\nDA:4,0\nDA:7,1\nDA:8,0\nend_of_record\n' > "$R/.framer/logs/coverage/lcov.info"
  printf 'SF:%s\nFN:1,order\nFN:7,total\nDA:1,1\nDA:2,1\nDA:3,1\nDA:4,0\nDA:7,1\nDA:8,1\nend_of_record\n' "$R/sut/pkg/orders.py" > "$R/.framer/logs/gain/combined.info"
  python3 "$X" "$R" >/dev/null
  python3 "$CHECK" "$OUT"
  [ "$(f sut/pkg/orders.py '.functions | map(del(.outline)) | tojson')" = '[{"name":"order","line":1,"end":6,"lines":{"before":[2,4],"harness":null,"after":[3,4]}},{"name":"total","line":7,"end":8,"lines":{"before":[1,2],"harness":null,"after":[2,2]}}]' ]
  # The code view's map holds the same functions and the file's line count (testFramer-1mq.13).
  [ "$(j '.code["sut/pkg/orders.py"] | tojson')" = "{\"kind\":\"sut\",\"lines\":$(wc -l < "$R/sut/pkg/orders.py"),\"functions\":[[\"order\",1,6],[\"total\",7,8]]}" ]
  # A harness test file's functions are its tests' defs.
  [ "$(j '.code["harness/unit/test_orders.py"].kind')" = harness ]
  [ "$(j '.code["harness/unit/test_orders.py"].functions[0] | tojson')" = "[\"test_big_order_is_refused\",1,8]" ]
}

# gate_cov: add sut/pkg/gate.py, never called before and called after with
# n >= 0 that never reaches 3. Its error branch never runs.
gate_cov() {
  printf 'def gate(n):\n    if n < 0:\n        raise ValueError("negative")\n    for i in range(n):\n        if i == 3:\n            return i\n    return -1\n' > "$R/sut/pkg/gate.py"
  local b a
  b='{"executed_lines":[1],"missing_lines":[2,3,4,5,6,7],"executed_branches":[],"missing_branches":[[2,3],[2,4],[4,5],[4,7],[5,6],[5,4]],"summary":{}}'
  a='{"executed_lines":[1,2,4,5,7],"missing_lines":[3,6],"executed_branches":[[2,4],[4,5],[4,7],[5,4]],"missing_branches":[[2,3],[5,6]],"summary":{}}'
  jq --argjson g "$b" '.files["pkg/gate.py"] = $g' "$R/.framer/logs/coverage/coverage.json" > "$R/c.json" && mv "$R/c.json" "$R/.framer/logs/coverage/coverage.json"
  jq --argjson g "$a" '.files["pkg/gate.py"] = $g' "$R/.framer/logs/gain/combined.json" > "$R/c.json" && mv "$R/c.json" "$R/.framer/logs/gain/combined.json"
  printf 'g1\tsut/pkg/gate.py\t2\tsurvived\t< -> <=\tboundary\ng2\tsut/pkg/gate.py\t3\tno-tests\t"negative" -> "XX"\tstring\ng3\tsut/pkg/gate.py\t7\tkilled\t-1 -> 1\tnumber\n' >> "$R/.framer/gain/mutants-after.tsv"
}

# arms_of <function>: "label:before/after" for each arm, depth first.
arms_of() {
  f sut/pkg/gate.py ".functions[] | select(.name == \"$1\") | [.outline.decisions[] | recurse(.arms[].decisions[]) | .arms[] | \"\\(.label):\\(.state.before)/\\(.state.after)\"] | join(\",\")"
}

@test "branch tree: each arm is taken, not taken or never reached, before and after, from tree-sitter and the branch arcs" {
  command -v uv >/dev/null || skip "needs uv"
  make_run wrap
  gate_cov
  python3 "$X" "$R" >/dev/null
  python3 "$CHECK" "$OUT"
  [ "$(j .measured.outline)" = true ]
  [ "$(f sut/pkg/gate.py .structure.by)" = "tree-sitter 0.25.2, tree-sitter-python 0.25.0" ]
  # coverage.json here has no functions map, so the outline names them.
  [ "$(f sut/pkg/gate.py '[.functions[] | [.name, .line, .end] | join(":")] | join(",")')" = "gate:1:7" ]
  run arms_of gate
  echo "$output"
  [ "$output" = "then:unreached/not-taken,no else:unreached/taken,body:unreached/taken,exit:unreached/taken,then:unreached/not-taken,no else:unreached/taken" ]
  [ "$(f sut/pkg/gate.py '[.functions[0].outline.decisions[] | "\(.kind)@\(.line):\(.state.before)/\(.state.after)"] | join(",")')" = "if@2:never-ran/ran,loop@4:never-ran/ran" ]
  # The implicit arms read the arcs, the others their own lines.
  [ "$(f sut/pkg/gate.py '[.functions[0].outline.decisions[0].arms[] | .via] | join(",")')" = "lines,branches" ]
}

@test "branch tree: mutants pin to the innermost decision or arm, and the rest stay on the function" {
  command -v uv >/dev/null || skip "needs uv"
  make_run wrap
  gate_cov
  python3 "$X" "$R" >/dev/null
  [ "$(f sut/pkg/gate.py '.functions[0].outline.decisions[0].mutants | join(",")')" = g1 ]
  [ "$(f sut/pkg/gate.py '.functions[0].outline.decisions[0].arms[0].decisions[0] | "\(.kind):\(.mutants | join(","))"')" = exit:g2 ]
  # The last return is the normal way out, so its mutant sits on the function.
  [ "$(f sut/pkg/gate.py '.functions[0].outline.mutants | join(",")')" = g3 ]
  # Hostile source text in a decision stays as written.
  [[ "$(f sut/pkg/orders.py '.functions[0].outline.decisions[0].arms[0].decisions[0].text')" == *'<img src=x onerror="window.__pwned=1">'* ]]
}

@test "branch tree: with tree-sitter off, functions have no outline and the file says why" {
  make_run wrap
  FRAMER_OUTLINE=off python3 "$X" "$R" >/dev/null
  python3 "$CHECK" "$OUT"
  [ "$(j .measured.outline)" = false ]
  [ "$(f sut/pkg/orders.py '.structure | tojson')" = '{"by":null,"note":"FRAMER_OUTLINE is off"}' ]
  [ "$(f sut/pkg/orders.py '.functions | length')" = 0 ]
}

@test "check.py: an outline that pins a mutant the file doesn't hold fails" {
  command -v uv >/dev/null || skip "needs uv"
  make_run wrap
  gate_cov
  python3 "$X" "$R" >/dev/null
  c=$(jq -r '.project.groups[] | select(.id == "pkg") | .chunk' "$OUT")
  jq '(.files[] | select(.path == "sut/pkg/gate.py") | .functions[0].outline.mutants) += ["ghost"]' "$R/.framer/viewer/explore/$c" > "$BATS_TEST_TMPDIR/bad.json"
  run python3 "$CHECK" "$BATS_TEST_TMPDIR/bad.json"
  [ "$status" -eq 1 ]
  [[ "$output" == *"pins mutants the file doesn't hold: ['ghost']"* ]]
}

@test "tree: cobertura and jacoco XML read through their connectors, and a .tree.json reads as written" {
  make_run recon
  rm "$R/.framer/logs/coverage/coverage.json"
  cp "$BATS_TEST_DIRNAME/../../tests/connectors/samples/jacoco.xml" "$R/.framer/logs/coverage/jacoco.xml"
  python3 "$X" "$R" >/dev/null
  python3 "$CHECK" "$OUT"
  [ "$(j .reports.before.format)" = jacoco ]
  [[ "$(j '[.project.groups[].id] | join(",")')" == *"shop.cart"*"shop.price"* ]]
  rm "$R/.framer/logs/coverage/jacoco.xml"
  python3 "$BATS_TEST_DIRNAME/tree/lcov.py" /dev/stdin <<<$'SF:pkg/orders.py\nDA:1,1\nDA:2,0\nend_of_record' > "$R/.framer/logs/coverage/odd.tree.json"
  python3 "$X" "$R" >/dev/null
  [ "$(j .reports.before.format)" = lcov ]
  [ "$(f sut/pkg/orders.py '.coverage.before.lines | tojson')" = '{"hit":[1],"miss":[2]}' ]
}

@test "tree: a rerun keeps the chunks the last index named, and drops older ones" {
  make_run recon
  python3 "$X" "$R" >/dev/null
  first=$(j '[.project.groups[].chunk] | join(" ")')
  make_run build
  echo "# changed" >> "$R/sut/pkg/orders.py"
  python3 "$X" "$R" >/dev/null
  second=$(j '[.project.groups[].chunk] | join(" ")')
  [ "$first" != "$second" ]
  for c in $first $second; do [ -f "$R/.framer/viewer/explore/$c" ]; done
  echo "# again" >> "$R/sut/pkg/orders.py"
  python3 "$X" "$R" >/dev/null
  gone=$(comm -23 <(tr ' ' '\n' <<<"$first" | sort) <(tr ' ' '\n' <<<"$second" | sort) | head -1)
  [ -n "$gone" ] && [ ! -e "$R/.framer/viewer/explore/$gone" ]
  python3 "$CHECK" "$OUT"
}

@test "tree: a researched connector in .framer/connectors reads a format the rig has none for, if its output passes check.py" {
  make_run recon
  rm "$R/.framer/logs/coverage/coverage.json"
  printf 'HITS pkg/orders.py 1 2 3\nMISS pkg/orders.py 4\n' > "$R/.framer/logs/coverage/odd.json"
  mkdir -p "$R/.framer/connectors"
  cat > "$R/.framer/connectors/hits.py" <<'PY'
FORMAT = "hits"
def accepts(text):
    return text.startswith("HITS ")
def parse(text, base):
    rec = {}
    for line in text.splitlines():
        kind, path, *nums = line.split()
        r = rec.setdefault(path, {"path": path, "hit": set(), "miss": set(), "branches": {}, "functions": []})
        r["hit" if kind == "HITS" else "miss"].update(int(n) for n in nums)
    return list(rec.values()), None
PY
  python3 "$X" "$R" >/dev/null
  python3 "$CHECK" "$OUT"
  [ "$(j .reports.before.format)" = hits ]
  [ "$(f sut/pkg/orders.py '.coverage.before.lines | tojson')" = '{"hit":[1,2,3],"miss":[4]}' ]
  # One whose output breaks the schema is dropped, and so is one that raises.
  sed -i 's/"hit": set()/"hit": None/' "$R/.framer/connectors/hits.py"
  printf 'def accepts(text):\n    raise RuntimeError("boom")\n\n\ndef parse(text, base):\n    return [], None\n' > "$R/.framer/connectors/a_broken.py"
  run python3 "$X" "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"skipped .framer/connectors/a_broken.py: boom"* ]]
  [ "$(j .reports.before)" = null ]
}

# testFramer-1mq.5: run bp-pc2's tree said 1645 killed after where gain.md
# said 1644, since a wording-only mutant a new test killed counted as
# killed. Its 7 left out before had no test, so the page also counted them
# on lines no test runs. A left-out mutant now counts with the survivors of
# its class, which the page takes left_out from, so every bucket is scored.
@test "tree: a left-out mutant is never counted killed or on lines no test runs" {
  run python3 - "$BATS_TEST_DIRNAME" <<'PY'
import json, sys
sys.path.insert(0, sys.argv[1])
import explore
def m(before, after, cb=None, ca=None):
    return {"outcome": {"before": before, "after": after}, "class": {"before": cb, "after": ca}}
ms = [m("killed", "killed"), m("survived", "killed", "behavior"), m("survived", "survived", "behavior", "behavior"),
      m("survived", "killed", "wording-only"), m("no-tests", "survived", None, "wording-only"),
      m("no-tests", "killed", None, None)]
for side in ("before", "after"):
    print(json.dumps(explore.mutant_counts(ms, side), sort_keys=True))
PY
  echo "$output"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = '{"killed": 1, "left_out": 2, "no_tests": 1, "other": 0, "survived": 4, "survived_by_class": {"behavior": 2, "wording-only": 2}, "total": 6}' ]
  [ "${lines[1]}" = '{"killed": 3, "left_out": 2, "no_tests": 0, "other": 0, "survived": 3, "survived_by_class": {"behavior": 1, "wording-only": 2}, "total": 6}' ]
}
