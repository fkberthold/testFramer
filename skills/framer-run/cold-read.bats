#!/usr/bin/env bats
# What a cold-read panel found in run demo-qs-2's export, each held by the rig
# so the next run's pages get it right: counts that add up, points from
# counts, a withdrawn conflict that drops, known bugs no test pins, the
# harness and SUT code in the export, and file citations that open at their line.

bats_require_minimum_version 1.5.0

setup() {
  load "$BATS_TEST_DIRNAME/../../tests/helpers"
  isolate_home
  S="$BATS_TEST_DIRNAME"
  V="$S/../../templates/framer/viewer"
  R="$BATS_TEST_TMPDIR/run"
  mkdir -p "$R/.framer" "$R/sut/app" "$R/harness/unit"
}

py() { (cd "$S" && python3 -c "$1"); }

@test "canon: the bead ledger must add up to the beads to build, and a page's count of them is held to it" {
  F="$BATS_TEST_TMPDIR/f.json"
  printf '%s' '{"plan.planned":{"value":76},"plan.reserve":{"value":0},"beads.added":{"value":3},"beads.to_build":{"value":79},"beads.merged":{"value":14},"beads.unfinished":{"value":65},"beads.in_progress":{"value":0}}' > "$F"
  run py "import canon, json
f = json.load(open('$F'))
print(canon.check_facts(f))
print(canon.check({'REPORT': '14 of the 79 beads to build merged, with 65 beads unfinished.'}, f))
print(canon.check({'REPORT': '14 of the 76 beads to build merged, with 68 beads unfinished.'}, f))
f['beads.unfinished']['value'] = 68
print(canon.check_facts(f))"
  echo "$output"
  [ "${lines[0]}" = "[]" ]
  [ "${lines[1]}" = "[]" ]
  [[ ${lines[2]} == *"says 76 beads to build, and beads.to_build is 79"* ]]
  [[ ${lines[2]} == *"says 68 beads unfinished, and beads.unfinished is 65"* ]]
  [[ ${lines[3]} == *"14 merged + 68 unfinished + 0 in progress + 0 not started is 82, and beads.to_build is 79"* ]]
}

@test "canon: a points change comes from counts, and a page that subtracts rounded percents fails" {
  F="$BATS_TEST_TMPDIR/f.json"
  printf '%s' '{"gain.branches.before":{"value":779},"gain.branches.after":{"value":792},"gain.branches.total":{"value":1400},"gain.branches.points":{"value":0.9}}' > "$F"
  run py "import canon, json
f = json.load(open('$F'))
print(canon.check({'REPORT': 'Branches covered +13 branches, +0.9 points'}, f))
print(canon.check({'REPORT': 'Branches covered +13 branches, +1.0 points'}, f))
f['gain.branches.points']['value'] = 1.0
print(canon.check_facts(f))"
  echo "$output"
  [ "${lines[0]}" = "[]" ]
  [[ ${lines[1]} == *"says +1.0 points, and gain.branches.points is 0.9"* ]]
  [[ ${lines[2]} == *"gain.branches.points is 1.0, and 13 of 1400 branches is 0.9 points"* ]]
}

@test "canon: per-file mutant bases can't sum past the scored mutants, as a run base would" {
  F="$BATS_TEST_TMPDIR/f.json"
  printf '%s' '{"gain.mutants.scored":{"value":3447},"gain.mutants.module.stats.run":{"value":2313},"gain.mutants.module.utils.run":{"value":730},"gain.mutants.module.other.run":{"value":404}}' > "$F"
  run py "import canon, json
f = json.load(open('$F'))
print(canon.check_facts(f))
f['gain.mutants.module.other.run']['value'] = 435
print(canon.check_facts(f))"
  echo "$output"
  [ "${lines[0]}" = "[]" ]
  [[ ${lines[1]} == *"per-file mutant bases sum to 3478, and gain.mutants.scored is 3447"* ]]
}

@test "facts: an entry whose claim says it supersedes another drops that one and its conflict" {
  cat > "$R/.framer/expectations.md" <<'EOF'
# Expectations

### doc-1 (rank 1) [claude]
Claim: calmar() is NaN at zero drawdown.
Source: sut/CHANGELOG.md:354
Conflict: sut/app/stats.py:2 divides by zero, a run printed "calmar inf" [claude]

### doc-7 (rank 2) [claude]
Claim: max_drawdown() of these prices is -0.0417.
Conflict: a run printed -0.0455 [claude]

### doc-8 (rank 2) [claude]
Claim: max_drawdown() of these prices is -0.0455. This entry supersedes doc-7. Its Conflict line is withdrawn.
EOF
  python3 "$S/facts.py" "$R" > /dev/null
  run python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["entries.count"]["value"], d["entries.conflicts"]["value"], "entry.doc-7" in d)' "$R/.framer/docs/facts.json"
  echo "$output"
  [ "$output" = "2 1 False" ]
}

@test "facts: branch points come from counts, the beads to build, and a spend stop from run.env" {
  cp "$S/../../tests/fixtures/docs-data/gain-run12-final.md" "$R/.framer/gain.md"
  printf 'CHECK_STOP=75\nCLOCK=unclocked\nCHECK_STOP=360\nCHECK_STOP=195\nSPEND_CAP_USD=120\nSPEND_AT_STOP_USD=91\n' > "$R/.framer/run.env"
  python3 "$S/facts.py" "$R" > /dev/null
  run python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
v = lambda k: (d.get(k) or {}).get("value")
b, a, t = v("gain.branches.before"), v("gain.branches.after"), v("gain.branches.total")
print(v("gain.branches.points") == round(100.0 * (a - b) / t, 1) if None not in (b, a, t) else "no counts")
print(v("run.spend_cap_usd"), v("run.spend_at_stop_usd"), v("run.planned_stop"), v("run.check_stop"))' "$R/.framer/docs/facts.json"
  echo "$output"
  [ "${lines[0]}" = "True" ]
  [ "${lines[1]}" = "120 91 360 195" ]
  run python3 -c 'import facts; print(facts.points(13, 1400))'
  cd "$S" && run python3 -c 'import facts; print(facts.points(13, 1400))'
  [ "$output" = "0.9" ]
}

@test "facts: a bug cited at a comment line moves to the code under it, so one bug has one line" {
  printf 'def f(p):\n    if p == "x":\n        return 1\n    # Default: return original data\n    return 0\n' > "$R/sut/app/utils.py"
  run py "import facts
F = facts.Facts('$R')
print(facts.sut_code_ref(F, 'falls through at sut/app/utils.py:4'), facts.sut_code_ref(F, 'sut/app/utils.py:5'))"
  echo "$output"
  [ "$output" = "sut/app/utils.py#L5 sut/app/utils.py#L5" ]
}

@test "facts: a bug's card finds the docstring line that offers the value its test expects" {
  printf 'def avg(r, aggregate=None):\n    """Average return per period.\n\n    Args:\n        aggregate (str): period (%s)\n    """\n    return r\n' "'D', 'M'" > "$R/sut/app/stats.py"
  run py "import facts
F = facts.Facts('$R')
print(facts.doc_evidence(F, 'docstring sut/app/stats.py:2', \"aggregate='M' groups by month\", 'Average return per period.'))
print(facts.doc_evidence(F, 'docstring sut/app/stats.py:2', 'a plain claim', 'Average return per period.'))"
  echo "$output"
  [[ ${lines[0]} == "('sut/app/stats.py#L5', \"aggregate (str): period ('D', 'M')\")" ]]
  [ "${lines[1]}" = "None" ]
}

@test "facts: an answered pick the code fails today, shown by a run, is a known bug until a merged test pins it" {
  run py "import facts
F = facts.Facts('$R')
F.out['picks.rows'] = {'value': [
 {'key': 'intent-doc-1', 'line': 3, 'state': 'answered', 'answer': 'doc. NaN, not inf.', 'word': 'doc',
  'evidence': 'ran probe.py: calmar inf (expectations doc-1) (expectations doc-1)', 'code': 'divides by zero',
  'ifs': [{'option': 'doc', 'text': 'tests assert NaN. Risk: the test fails today, which exposes a real bug.'}]},
 {'key': 'intent-char-3', 'line': 9, 'state': 'answered', 'answer': 'current', 'word': 'current',
  'evidence': 'ran probe.py: parity ok', 'ifs': [{'option': 'current', 'text': 'tests pin parity. Risk: none found today.'}]},
 {'key': 'intent-char-2', 'line': 12, 'state': 'answered', 'answer': 'escaped', 'word': 'escaped',
  'evidence': 'ran probe.py (expectations char-2)', 'ifs': [{'option': 'escaped', 'text': 'Risk: the code fails it today.'}]}]}
F.out['entries.rows'] = {'value': [{'id': 'doc-1', 'line': 5, 'conflict': 'a run printed calmar inf'},
                                   {'id': 'doc-9', 'line': 8, 'conflict': 'the docstring and code differ'}]}
F.out['plan.nodes'] = {'value': [{'id': 'b-zero', 'title': 'zero spread', 'driver': 'stake 3, pick intent-doc-1', 'oracle': 'doc-1'}]}
F.out['bead.b-zero.status'] = {'value': 'deferred'}
F.out['bugs.tests'] = {'value': ['t_html']}
F.out['bug.t_html.pick'] = {'value': 'intent-char-2'}
facts.bead_list = lambda root: [{'id': 'b-zero', 'notes': 'Findings: doc-1 real bug'}, {'id': 'b-dd', 'title': 'drawdown', 'notes': 'Findings: doc-10 real bug at utils.py:640'}]
F.out['bead.b-dd.status'] = {'value': 'deferred'}
facts.known_facts(F)
k = F.out['bugs.known']['value']
print([x['id'] for x in k], k[0]['entries'], [b['id'] + ':' + b['status'] for b in k[0]['beads']])
print([r['bead'] for r in F.out['bugs.reported']['value']])
F.out['bead.b-zero.status'] = {'value': 'closed'}
facts.known_facts(F)
print([x['id'] for x in F.out['bugs.known']['value']])"
  echo "$output"
  # The escape pick is pinned, char-3 agrees with the code, and doc-9's conflict names no run.
  [ "${lines[0]}" = "['intent-doc-1'] ['doc-1'] ['b-zero:deferred']" ]
  # A bead a known bug names isn't listed again as a worker's report.
  [ "${lines[1]}" = "['b-dd']" ]
  # Once the bead that pins it merges, it isn't known-not-pinned.
  [ "${lines[2]}" = "[]" ]
}

@test "report: a run file opens in the viewer's source panel at its line, the plan reads as one ledger" {
  run py "import report
assert report.src_route('.framer/gain.md', '#L9') == '#src/gain.md/L9'
assert report.src_route('harness/trace.tsv') == '#src/../harness/trace.tsv'
assert report.src_route('.framer/gain.md', '#beads') is None
p = report.Page('$R', lambda path, frag='': 'x/' + path + frag)
print(p.a('gain.md:9', '.framer/gain.md', '#L9'))
print(p.a('RECON.md', '.framer/RECON.md', raw=True))
f = {'plan.planned': 76, 'plan.reserve': 0, 'beads.added': 3, 'beads.to_build': 79, 'plan.skipped': 3, 'beads.total': 82}
p.v = lambda k: f.get(k)
p.n = lambda k: str(f.get(k))
print(p.plan_words())"
  echo "$output"
  [ "${lines[0]}" = '<a href="x/.framer/viewer/index.html#src/gain.md/L9">gain.md:9</a>' ]
  [ "${lines[1]}" = '<a href="x/.framer/RECON.md">RECON.md</a>' ]
  [ "${lines[2]}" = "76 tasks (beads) planned, plus 3 added during the build from the reserve queue, 79 beads to build. 3 more were left out of the plan, 82 beads in all." ]
}

@test "viewer: a #src route opens the file in the source panel with its line marked" {
  grep -qF 'var src = /^src\/(.+?)(?:\/L(\d+(?:-L?\d+)?))?$/.exec(h);' "$V/viewer.js"
  grep -qF 'openSource(url.pathname, src[2] || "", "")' "$V/viewer.js"
  node -e '
const re = /^src\/(.+?)(?:\/L(\d+(?:-L?\d+)?))?$/;
const a = re.exec("src/gain.md/L9"), b = re.exec("src/../harness/trace.tsv"), c = re.exec("src/docs/facts.json/L3-L5");
if (a[1] !== "gain.md" || a[2] !== "9" || b[1] !== "../harness/trace.tsv" || b[2] !== undefined || c[2] !== "3-L5") process.exit(1);'
}

@test "export: the harness, the SUT code Explore shows with its license, and a split facts.json go out, and #src links check" {
  printf 'def add(a, b):\n    return a + b\n' > "$R/sut/app/core.py"
  echo "MIT" > "$R/sut/LICENSE.txt"
  echo "not cited" > "$R/sut/app/other.py"
  echo "def test_add(): pass" > "$R/harness/unit/test_add.py"
  printf '#!/bin/sh\necho run\n' > "$R/harness/run"
  echo "scratch" > "$R/harness/unit/.cache"
  printf '# Recon\n' > "$R/.framer/RECON.md"
  printf 'SUT_URL=https://github.com/example/app.git\nSUT_COMMIT=66e0161d5388b20b12503598808cc51fa0280a59\n' > "$R/.framer/sut.env"
  mkdir -p "$R/.framer/viewer/explore"
  printf '%s' '{"schema":"explore-tree/1","run":"r","project":{"name":"r","groups":[]},"tests":[],"code":{"sut/app/core.py":{"lines":2,"functions":[["add",1,2]]}}}' > "$R/.framer/viewer/explore/tree.json"
  git -C "$R" init -q
  git -C "$R" add harness/unit/test_add.py harness/run
  python3 "$S/facts.py" "$R" > /dev/null
  python3 -c '
import json, sys
p = sys.argv[1]
d = json.load(open(p))
d["survivors.rows"] = {"value": [{"id": "m%d" % i, "pad": "x" * 200} for i in range(3500)], "source": "survivors.tsv"}
for i in range(2500):
    d["pad.%d" % i] = {"value": "y" * 100, "source": "test"}
json.dump(d, open(p, "w"))' "$R/.framer/docs/facts.json"
  O="$BATS_TEST_TMPDIR/out"
  run python3 "$S/export.py" export "$R" "$O" "$V"
  echo "$output" | grep -v '^ok ' || true
  [ "$status" -eq 0 ]
  for f in harness/unit/test_add.py harness/run sut/app/core.py sut/LICENSE.txt framer/docs/facts.json framer/docs/facts-lists.json; do
    [ -f "$O/$f" ] || { echo "missing $f"; false; }
  done
  [ ! -e "$O/sut/app/other.py" ]
  [ ! -e "$O/harness/unit/.cache" ]
  python3 -c '
import json, sys
s, l = json.load(open(sys.argv[1])), json.load(open(sys.argv[2]))
assert s["survivors.rows"]["value_in"] == "facts-lists.json" and len(l["survivors.rows"]) == 3500' "$O/framer/docs/facts.json" "$O/framer/docs/facts-lists.json"
  grep -qF 'href="framer/viewer/index.html#src/docs/facts.json"' "$O/index.html"
  grep -qF 'href="framer/viewer/index.html#src/docs/facts-lists.json"' "$O/index.html"
  grep -qF 'href="harness/run"' "$O/index.html" || grep -qF 'index.html#src/../harness/run"' "$O/index.html"
  # A #src link to a file or a line the export lacks fails the check.
  sed -i 's|#src/docs/facts.json"|#src/docs/gone.json"|' "$O/index.html"
  python3 - "$O" <<'EOF'
import hashlib, sys
o = sys.argv[1]
rows = open(o + "/export-manifest.tsv").read().split("\n")
raw = open(o + "/index.html", "rb").read()
out = []
for r in rows:
    f = r.split("\t")
    if f[0] == "index.html":
        f[1], f[2] = str(len(raw)), hashlib.sha256(raw).hexdigest()
    out.append("\t".join(f))
open(o + "/export-manifest.tsv", "w").write("\n".join(out))
EOF
  run python3 "$S/export.py" check "$O"
  [ "$status" -eq 1 ]
  [[ $output == *"no file framer/docs/gone.json for the source panel"* ]]
}

@test "explore: every ranked risk area parses, a file path in its title included" {
  mkdir -p "$R/.framer/recon"
  cat > "$R/.framer/recon/stakes.md" <<'EOF'
STATUS: done
RISK: sut/app/stats.py
---
Ranked areas [claude]:
1. Metric math, sut/app/stats.py (3616 lines, 81 top-level defs). Rank 1 in hotspots.
2. Reports, sut/app/reports.py (2622 lines). Rank 2.
3. Data prep, sut/app/utils.py. Rank 3: 28 fixes.
4. Plots, sut/app/_plotting/ (ranks 4 and 5). Visual only, lower cost.
EOF
  run py "import explore
class Run:
    def read(self, *p):
        try:
            return open('$R/' + '/'.join(p)).read()
        except OSError:
            return None
s = explore.stakes(Run(), ['sut/app/stats.py', 'sut/app/reports.py', 'sut/app/utils.py'])
for a in s['areas']:
    print(a['id'], '|', a['title'], '|', a['files'])"
  echo "$output"
  [ "${lines[0]}" = "area 1 | Metric math | ['sut/app/stats.py']" ]
  [ "${lines[1]}" = "area 2 | Reports | ['sut/app/reports.py']" ]
  [ "${lines[2]}" = "area 3 | Data prep | ['sut/app/utils.py']" ]
  [ "${lines[3]}" = "area 4 | Plots | []" ]
}

@test "docs: an answered pick drops its until-you-answer words, and an unfilled guide isn't linked" {
  run py "import docs_layout
docs_layout.with_names = lambda c, t: t
p = {'key': 'intent-char-3', 'q': 'Should the page match?', 'answer': 'current', 'rec': 'char', 'took_rec': False,
     'why': 'A stake is not a spec. The build goes on with char-3 until you answer.', 'unanswered': 'it stays char.',
     'level': 'e2e with a characterization oracle now (char-3), spec once you answer'}
print(docs_layout.brief(None, dict(p, state='answered')))
print(docs_layout.brief(None, dict(p, state='open')))"
  echo "$output"
  # The answered brief ends at the why, the open one keeps every interim word.
  [[ $output == *"Recommended: char. A stake is not a spec."$'\n'"Pick intent-char-3. The user hasn't answered it."* ]]
  [[ $output == *"until you answer. If unanswered: it stays char. Level: e2e with a characterization oracle now (char-3), spec once you answer" ]]
  printf '# Harness guide\n\n<!--\nFormat.\n-->\n\n## Architecture\n\n<One paragraph.>\n' > "$R/.framer/guide.md"
  printf '# Likely questions\n\n## Why this oracle\n\nBecause doc-1 says so.\n' > "$R/.framer/questions.md"
  run py "import docs_layout
class C: root = '$R'
print(docs_layout.filled(C, 'guide.md'), docs_layout.filled(C, 'questions.md'), docs_layout.filled(C, 'none.md'))"
  echo "$output"
  [ "$output" = "False True False" ]
}

@test "provenance: the answer to the pick about an entry the Oracle cites outranks a docstring cited beside it" {
  run python3 -c "
import sys
sys.path.insert(0, '$S/../framer-gate')
import provenance
f = {'Kind': 'spec', 'Oracle': 'char-2, docstring sut/app/reports.py:221', 'Driver': 'stake 4, pick intent-char-2'}
print(provenance.kind_from(f, True, {'intent-char-2': 'escaped'}))
f['Driver'] = 'stake 4'
print(provenance.kind_from(f, True, {'intent-char-2': 'escaped'}))"
  echo "$output"
  [ "${lines[0]}" = "('spec', \"the user's answer to intent-char-2: escaped\")" ]
  [ "${lines[1]}" = "('spec', 'docstring sut/app/reports.py:221')" ]
}

# --- Round 2 (cold-read panel 2 on demo-qs-2, rehearsals/demo/demo-qs-2-panel-2.md) ---

@test "canon (panel 2): a row count read as probes, survivors on another base, a function row in functions and reports per bead each fail" {
  F="$BATS_TEST_TMPDIR/f.json"
  printf '%s' '{"writer.kills.deliberate":{"value":41},"gain.mutants.survived":{"value":1417},"checked.fnprobe.before.deliberate":{"value":92},"bugs.reported.count":{"value":10}}' > "$F"
  run py "import canon, json
f = json.load(open('$F'))
print(canon.check({'REPORT': 'Forced changes (probes) a merged test caught with its own check: 41 distinct probes. Reported by a worker, not confirmed: 10.',
                   'PRESENT': '1582 in all, 1321 left, 1417 still survive', 'gain': '| Functions (constant return) | 92 of 212, 43.4% |'}, f))
print(canon.check({'REPORT': 'Forced changes (probes) a merged test caught with its own check: 67. Reported by a worker, not confirmed: 12 beads.'}, f))
print(canon.check({'PRESENT': '1582 in all, 1321 left, 1421 still survive', 'gain': '| Functions (constant return) | 30 of 106, 28.3% |'}, f))"
  echo "$output"
  [ "${lines[0]}" = "[]" ]
  [[ ${lines[1]} == *"says 67 distinct probes a merged test catches on purpose, and writer.kills.deliberate is 41"* ]]
  [[ ${lines[1]} == *"says 12 bugs a worker reported, and bugs.reported.count is 10"* ]]
  [[ ${lines[2]} == *"says 1421 mutants that still survive, and gain.mutants.survived is 1417"* ]]
  [[ ${lines[2]} == *"says 30 function outcomes checked on purpose before, and checked.fnprobe.before.deliberate is 92"* ]]
}

@test "canon (panel 2): survivor kills, the line gain's parts and the decision rows must add up in the facts" {
  F="$BATS_TEST_TMPDIR/f.json"
  printf '%s' '{"gain.mutants.scored":{"value":3447},"gain.mutants.before":{"value":1390},"gain.mutants.no_test":{"value":506},"survivors.count":{"value":1582},"survivors.accepted":{"value":31},"survivors.killed":{"value":119},"survivors.test_killed":{"value":15},"gain.mutants.all.new":{"value":134},"survivors.survive":{"value":1417},"gain.mutants.survived":{"value":1417},"gain.risk_modules.gain":{"value":14},"gain.other_files.gain":{"value":2},"gain.lines.delta":{"value":16},"checked.fnprobe.before.deliberate":{"value":92},"checked.arm.before.deliberate":{"value":67},"checked.cond.before.deliberate":{"value":28},"checked.before.deliberate":{"value":187}}' > "$F"
  run py "import canon, json
f = json.load(open('$F'))
print(canon.check_facts(f))
f['survivors.killed']['value'] = 115
f['survivors.survive']['value'] = 1321
f['gain.other_files.gain']['value'] = 0
f['checked.fnprobe.before.deliberate']['value'] = 30
print(canon.check_facts(f))"
  echo "$output"
  [ "${lines[0]}" = "[]" ]
  [[ ${lines[1]} == *"15 killed by their own tests + 115 by others is 130, and gain.mutants.all.new is 134"* ]]
  [[ ${lines[1]} == *"1321 still survive in survivors.tsv, and gain.mutants.survived is 1417"* ]]
  [[ ${lines[1]} == *"14 in risk modules + 0 elsewhere is 14, and gain.lines.delta is 16"* ]]
  [[ ${lines[1]} == *"function, arm and condition rows sum to 125, and checked.before.deliberate is 187"* ]]
}

@test "facts: probe kills count distinct probes, and checked on purpose by checked.json's results" {
  mkdir -p "$R/.framer/gain" "$R/.framer/checked"
  printf '# probe\tfile\tbead\ttest\tminute\tresult\nsut/app/s.py:f:3:1:fn:none\tsut/app/s.py\tb1\tharness/unit/t.py::test_a\t-\tcaught\nsut/app/s.py:f:3:1:fn:none\tsut/app/s.py\tb1\tharness/unit/t.py::test_b\t-\tcaught\nsut/app/s.py:f:5:5:arm:T\tsut/app/s.py\tb1\tharness/unit/t.py::test_a\t-\tcaught\n' > "$R/.framer/gain/probe-kills.tsv"
  printf 'id\tafter\tcatch_after\nsut/app/s.py:f:3:1:fn:none\tchecked\tdeliberate\nsut/app/s.py:f:5:5:arm:T\tchecked\tincidental\n' > "$R/.framer/checked/results.tsv"
  python3 "$S/facts.py" "$R" > /dev/null
  run python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); v=lambda k: d[k]["value"]; print(v("writer.kills.count"), v("writer.kills.distinct"), v("writer.kills.deliberate"), v("writer.kills.other"), v("writer.kills.probes")[0]["tests"])' "$R/.framer/docs/facts.json"
  echo "$output"
  [ "$output" = "3 2 1 1 ['harness/unit/t.py::test_a', 'harness/unit/t.py::test_b']" ]
}

@test "facts: a report of a pinned bug's line leaves the list, reports on one line merge, and the CHANGELOG item for its function comes along" {
  printf 'def f(p):\n    if p == "x":\n        return 1\n    # Default: return original data\n    return 0\n' > "$R/sut/app/utils.py"
  printf 'def ulcer(r):\n    return r\n\ndef upi(r):\n    return ulcer(r)\n' > "$R/sut/app/stats.py"
  printf '# Changes\n\n- ulcer: Returns NaN when flat\n- Fixed `ulcer()` on frames\n  and `ulcer()` in passing\n' > "$R/sut/CHANGELOG.md"
  run py "import facts
F = facts.Facts('$R')
F.out['bugs.tests'] = {'value': ['t1']}
F.out['bug.t1.code'] = {'value': 'sut/app/utils.py#L5'}
F.out['bug.t1.cause'] = {'value': 'sut/app/utils.py::f'}
F.out['value_tests.rows'] = {'value': [{'bead': 'b-ulcer', 'function': 'ulcer'}]}
rep = [{'bead': 'b-cmp', 'title': 'compare', 'text': 'real bug, M falls through at sut/app/utils.py:4'},
       {'bead': 'b-ulcer', 'title': 'ulcer', 'text': 'real bug at sut/app/stats.py:2 divides by n - 1'},
       {'bead': 'b-upi', 'title': 'upi', 'text': 'real bug sut/app/stats.py:2 ulcer divides by N-1'}]
out, same = facts.merge_reports(F, rep)
print([r['bead'] for r in out], [a['bead'] for a in out[0]['also']], same)
print([x['line'] for x in out[0]['changelog']['lines']])"
  echo "$output"
  [ "${lines[0]}" = "['b-ulcer'] ['b-upi'] [{'bead': 'b-cmp', 'title': 'compare', 'cause': 'sut/app/utils.py::f'}]" ]
  # The list items about ulcer, not a passing mention.
  [ "${lines[1]}" = "[3, 4]" ]
}

@test "facts: value tests by file come from the plan's checked-decision beads and their status" {
  printf 'def sharpe(r):\n    return r\n\ndef cagr(r):\n    return r\n\ndef kurtosis(r):\n    return r\n' > "$R/sut/app/stats.py"
  python3 - "$R/.framer/plan.json" <<'PY'
import json, sys
d = lambda fn, line, n: "checked.py found these in `%s` (sut/app/stats.py:%d): 2 decisions up to %d tests run and none check." % (fn, line, n)
json.dump({"nodes": [{"id": "b-sharpe", "description": d("sharpe", 1, 35)}, {"id": "b-cagr", "description": d("cagr", 4, 9)},
                     {"id": "b-kurt", "description": d("kurtosis", 7, 25)}, {"id": "b-cap", "description": "Copies the harness"}]},
          open(sys.argv[1], "w"))
PY
  run py "import facts
F = facts.Facts('$R')
F.out.update({'bead.b-sharpe.status': {'value': 'deferred'}, 'bead.b-cagr.status': {'value': 'deferred'}, 'bead.b-kurt.status': {'value': 'closed'}})
facts.value_test_facts(F)
v = lambda k: F.out[k]['value']
print(v('value_tests.merged'), v('value_tests.unmerged'), v('value_tests.file.stats.merged'), v('value_tests.file.stats.planned'), v('value_tests.file.stats.functions'), F.out['value_tests.file.stats']['label'])
print([r['function'] for r in v('value_tests.rows')])"
  echo "$output"
  [ "${lines[0]}" = "1 2 1 3 3 \`stats.py\`" ]
  # Merged first, then the unmerged most run by the project's own tests.
  [ "${lines[1]}" = "['kurtosis', 'sharpe', 'cagr']" ]
}

@test "facts: pins per cause, the rules the pins found past recon's conflicts, and a note's comment line moved to its code" {
  printf 'def f(p):\n    if p == "x":\n        return 1\n    # Default: return original data\n    return 0\n' > "$R/sut/app/utils.py"
  run py "import facts
F = facts.Facts('$R')
F.out['bugs.tests'] = {'value': ['t1', 't2', 't3']}
F.out['bugs.causes'] = {'value': [{'id': 'sut/app/utils.py::f', 'file': 'sut/app/utils.py', 'function': 'f', 'tests': ['t1', 't2']},
                                  {'id': 'sut/app/r.py::html', 'file': 'sut/app/r.py', 'function': 'html', 'tests': ['t3']}]}
F.out['entries.rows'] = {'value': [{'id': 'doc-1', 'conflict': 'a run printed inf'}, {'id': 'doc-30'}, {'id': 'doc-42'}]}
F.out.update({'bug.t1.entry': {'value': 'doc-30'}, 'bug.t2.entry': {'value': 'doc-42'}, 'bug.t3.pick': {'value': 'intent-char-2'}, 'bug.t3.entry': {'value': 'char-2'},
              'bug.t2.found': {'value': 'sut/app/utils.py:4 falls through'}})
facts.pin_facts(F)
v = lambda k: F.out[k]['value']
print(v('bugs.cause.f.tests'), v('bugs.cause.html.tests'), v('bugs.rules'), v('bugs.rules.new'))
print(v('bug.t2.moved'), 'bug.t1.moved' in F.out)"
  echo "$output"
  [ "${lines[0]}" = "2 1 ['doc-30', 'doc-42', 'intent-char-2'] 3" ]
  [ "${lines[1]}" = "[['sut/app/utils.py:4', 'sut/app/utils.py#L5']] False" ]
}

@test "facts: TRACE's verdicts as counts, the weak tests by name" {
  printf 'file\ttest\tverdict\tkills_run\nharness/unit/t.py\ttest_a\tkeep\t9\nharness/unit/t.py\ttest_b\tredundant\t9\nharness/unit/t.py\ttest_c\tweak\t26\nharness/unit/t.py\ttest_d\texpected failure\t0\nharness/unit/t.py\ttest_e\tnot measured\t0\n' > "$R/harness/trace.tsv"
  run py "import facts
F = facts.Facts('$R')
facts.trace_facts(F)
v = lambda k: F.out[k]['value']
print(v('trace.keep'), v('trace.redundant'), v('trace.weak'), v('trace.expected_failure'), v('trace.unjudged'), [w['test'] for w in v('trace.weak.rows')])"
  echo "$output"
  [ "$output" = "1 1 1 1 1 ['test_c']" ]
}

@test "survivors: a survivor a merged test kills is killed though its own bead didn't merge, and the count line says how many still survive" {
  mkdir -p "$R/.framer/gain"
  printf '# id\tfile\tline\tchange\tclass\tequivalent\twhy\napp.m__mutmut_1\tsut/app/m.py\t2\t> -> >=\tbehavior\tno\tboundary [claude]\napp.m__mutmut_2\tsut/app/m.py\t3\t+ -> -\tbehavior\tno\tsign [claude]\napp.m__mutmut_3\tsut/app/m.py\t4\t"a" -> "XXaXX"\twording-only\tno\ttext [claude]\n' > "$R/.framer/gain/survivors-before.tsv"
  printf 'app.m__mutmut_1\tsut/app/m.py\t2\tkilled\t> -> >=\tboundary\n' > "$R/.framer/gain/mutants-harness.tsv"
  printf '[{"id": "b-open", "status": "deferred", "description": "x\\n\\nDriver: survivor app.m__mutmut_1, survivor app.m__mutmut_2\\n"}]' > "$BATS_TEST_TMPDIR/beads.json"
  run python3 "$S/survivors.py" report "$R" "$BATS_TEST_TMPDIR/beads.json"
  echo "$output"
  [ "${lines[0]}" = "# 3 in all, 1 turned into tests (0 killed, 0 survived the kill check), 1 accepted, 1 killed by other tests, 0 left, 1 still survive" ]
  [[ $output == *$'app.m__mutmut_1\tsut/app/m.py\t2\t> -> >=\tbehavior\tkilled\tb-open\tkilled by the mutation run, its own bead not merged'* ]]
  [[ $output == *$'app.m__mutmut_2\tsut/app/m.py\t3\t+ -> -\tbehavior\ttest-open\tb-open'* ]]
}

@test "explore: a Python function ends at ast's end_lineno, a merge's kill check splits its own kills, and a doc row must name its file" {
  run py "import explore
fns = [{'name': 'greeks', 'line': 2, 'end': 4}, {'name': 'other', 'line': 9, 'end': 9}]
explore.py_ends(fns, 'sut/app/s.py', '@dec\ndef greeks(r):\n    x = 1\n    return dict(\n        a=x,\n        b=r,\n    )\n\ndef other():\n    pass\n')
print([(f['name'], f['end']) for f in fns])"
  echo "$output"
  [ "$output" = "[('greeks', 7), ('other', 10)]" ]
  mkdir -p "$R/.framer/gain" "$R/.framer/briefs"
  printf '## T+12 auto b-kurt\nMerge: `abc`, Kurtosis\n' > "$R/.framer/gate-log.md"
  printf '# mutant\tfile\tbead\ttest\tminute\tresult\nm1\tsut/app/s.py\tb-kurt\tt.test_k::test_a\t12\tkilled\nm2\tsut/app/s.py\tb-kurt\t-\t12\tkilled\nm3\tsut/app/s.py\tb-kurt\t-\t12\tkilled\n' > "$R/.framer/gain/survivor-kills.tsv"
  printf '# Build\n\n| Row | stats.py is big |\n| Row | Stats gained lines |\n' > "$R/.framer/BUILD.md"
  run py "import explore
r = explore.Run('$R')
n = explore.notes(r, {})[0]
print(len(n['killed']), n['killed_own'])
print([m['line'] for m in explore.mentions(r, ['sut/app/stats.py'])['sut/app/stats.py']])"
  echo "$output"
  [ "${lines[0]}" = "3 ['m1']" ]
  [ "${lines[1]}" = "[3]" ]
}

@test "viewer (panel 2): a prefix term before a digit is an id, a merge's kills split, and a stake's survivors say their files" {
  grep -qF 'var tail = /\w$/.test(w) ? "(?![\\w-])" : "(?!\\d)";' "$V/viewer.js"
  node -e '
const t = (w) => new RegExp("(?<![\\w-])" + w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + (/\w$/.test(w) ? "(?![\\w-])" : "(?!\\d)"), "gi");
if (t("char-").test("entry char-2 holds")) process.exit(1);
if (!t("char-").test("a char- id")) process.exit(2);'
  grep -qF '", " + own + " by its own tests and " + (kn - own) + " by tests already on main"' "$V/explore.js"
  grep -qF '" alone, " + surv + " mutants survived " + side + " a test that ran them"' "$V/explore.js"
  grep -qF 'link(m.doc + ".md:" + m.line, "#src/" + m.doc + ".md/L" + m.line)' "$V/explore.js"
}

@test "prose (panel 2): a sentence naming parts of the line gain names the rest or claims the sum, and a title line isn't evidence" {
  run py "import prose
f = {'gain.lines.delta': {'value': 16}, 'gain.module.stats.gain': {'value': 12}, 'gain.module.utils.gain': {'value': 2},
     'gain.module.reports.gain': {'value': 0}, 'gain.other_files.gain': {'value': 2}}
rec = {'id': 'r', 'text': 'Stats gained {gain.module.stats.gain} and utils {gain.module.utils.gain}, for {gain.lines.delta}.'}
print(prose.parts_problems('$R', f, rec))
print(prose.parts_problems('$R', f, dict(rec, text=rec['text'] + ' Others {gain.other_files.gain}.')))
c = prose.parse_claim('sum gain.module.stats.gain,gain.module.utils.gain,gain.other_files.gain to gain.lines.delta')
print(prose.parts_problems('$R', f, dict(rec, claims=[c])), prose.holds('$R', f, c))
print(prose.holds('$R', f, prose.parse_claim('sum gain.module.stats.gain,gain.module.utils.gain to gain.lines.delta')))
print(prose.parts_problems('$R', f, {'id': 'q', 'text': 'x', 'code': 'harness/README.md#L1'}))"
  echo "$output"
  [[ ${lines[0]} == *"names 12 + 2 of gain.lines.delta 16, so name the rest ({gain.other_files.gain})"* ]]
  [ "${lines[1]}" = "[]" ]
  [ "${lines[2]}" = "[] True" ]
  [ "${lines[3]}" = "12 + 2 is 14, not 16" ]
  [[ ${lines[4]} == *"code: cites harness/README.md#L1, a title line that holds none of the facts"* ]]
}

@test "report (panel 2): each headline's base, value tests per file, TRACE's verdicts, distinct probe kills, merged reports and the Recon row" {
  run py "import report
p = report.Page('$R', lambda path, frag='': 'x/' + path + frag)
f = {'gain.lines.total': 3145, 'gain.branches.total': 1400, 'gain.mutants.scored': 3447, 'checked.areas': ['core', 'data'],
     'checked.area.core.before.reached': 564, 'checked.area.core.after.reached': 582, 'checked.area.core.after.total': 894, 'bugs.count': 2,
     'value_tests.rows': [{'file': 'sut/app/stats.py', 'function': 'kurtosis', 'line': 7, 'merged': True, 'tests': 25},
                          {'file': 'sut/app/stats.py', 'function': 'sharpe', 'line': 1, 'merged': False, 'tests': 35}],
     'value_tests.file.stats.merged': 1, 'value_tests.file.stats.functions': 81,
     'trace.tests': 32, 'trace.keep': 13, 'trace.redundant': 11, 'trace.weak': 3, 'trace.expected_failure': 4, 'trace.unjudged': 1,
     'trace.weak.rows': [{'test': 'test_max_drawdown_ignores_price_scale'}],
     'checked.state': 'measured', 'writer.superseded': [], 'writer.gaps': [], 'writer.kills': [{}] * 67, 'writer.kills.count': 67,
     'writer.kills.probes': [{'probe': 'p1', 'tests': ['t_a', 't_b'], 'bead': 'b1', 'state': 'deliberate'}],
     'writer.kills.distinct': 45, 'writer.kills.deliberate': 41, 'writer.kills.other': 4,
     'bugs.known': [], 'bugs.reported': [{'bead': 'b-ulcer', 'title': 'ulcer', 'text': 'n - 1', 'also': [{'bead': 'b-upi', 'title': 'upi', 'text': 'N-1'}],
                                          'changelog': {'file': 'sut/CHANGELOG.md', 'function': 'ulcer', 'lines': [{'line': 3, 'text': '- ulcer: NaN'}]}}],
     'bugs.reported.count': 1, 'bugs.reported.beads': 2, 'bugs.reported.pinned': [{'bead': 'b-cmp', 'title': 'compare', 'cause': 'sut/app/utils.py::f'}],
     'entries.count': 89, 'entries.conflicts': 1, 'bugs.rules.new': 4}
p.v = lambda k: f.get(k)
p.n = lambda k: str(f.get(k)) if f.get(k) is not None else 'not measured'
print(p.b_bases())
print(p.b_value_tests())
print(p.b_trace_verdicts())
print(p.b_checked_writer())
print(p.b_bugs_known())
print(p.b_stages())"
  echo "$output"
  [[ $output == *"Each headline number has its own base:</p><ul class=\"note\"><li>Line coverage: of the project's 3145 code lines</li><li>Branch coverage: of 1400 branches</li><li>Mutants killed: of 3447 scored mutants</li><li>Math decision outcomes checked on purpose: of those a test reached, 564 before and 582 after, of 894 in all</li><li>Bugs found: distinct causes"* ]]
  [[ $output == *"a merged test holds 1 of its 81 functions to a documented or standard value ("*"kurtosis"*"The plan's value tests for 1 more didn't merge"*"sharpe"* ]]
  [[ $output == *"<li>Keep: 13"*"<li>Redundant: 11"*"<li>Weak: 3, killing no mutant on their own lines</li>"*"The weak ones: <code>test_max_drawdown_ignores_price_scale</code>"* ]]
  # No semicolon joins a list into one sentence.
  [[ $output != *"; "* ]]
  [[ $output == *"caught with its own check: 41 distinct probes. A merged bead's tests were written for 45 probes in all, in 67 test and probe pairs."* ]]
  [[ $output == *"<td>t_a, and 1 more</td>"*"checked on purpose"* ]]
  [[ $output == *"Reported by a worker, not confirmed: 1. 2 beads that didn't merge name them"* ]]
  [[ $output == *"Also <code>b-upi</code>"*"The project's CHANGELOG names <code>ulcer</code>"* ]]
  [[ $output == *"Bead <code>b-cmp</code> reports the pinned bug in <code>f</code> again"* ]]
  [[ $output == *"Before any test, recon saw the code break 1 of them. The build&#x27;s tests later found the code breaking 4 more rules"* ]]
}

@test "docs and gain (panel 2): before and after say what each measures, test runs follow the counts, and gain.md's function row counts outcomes" {
  run py "import docs_layout
class C:
    def __init__(s, f): s.f = f
    def v(s, k, d=None): return s.f.get(k, d)
print(docs_layout.BEFORE_AFTER)
print(docs_layout.runs_words(C({'harness.runs': 32, 'trace.tests': 32})))
print(docs_layout.runs_words(C({'harness.runs': 40, 'trace.tests': 32})))"
  echo "$output"
  [[ ${lines[0]} == "Before is the project's own tests, as recon measured them at the start. After counts"*"a run of the new tests alone at the end"* ]]
  [ "${lines[1]}" = "A test runs once per input set. Here each test ran once." ]
  [ "${lines[2]}" = "A test runs once per input set, so the 32 tests made 40 test runs." ]
  run grep -q "more test runs than tests" "$S/layouts/terms.json" "$S/docs_layout.py"
  [ "$status" -eq 1 ]
  run grep -q "measured at the end of the run\|both measured by the same tools" "$S/report.py" "$S/docs_layout.py"
  [ "$status" -eq 1 ]
  mkdir -p "$R/.framer/checked"
  python3 - "$R/.framer/checked/checked.json" <<'PY'
import json, sys
t = lambda d, r: {"checked": d, "deliberate": d, "incidental": 0, "unchecked": r - d, "not_reached": 0, "not_measured": 0,
                  "reached": r, "total": r, "pct": 100.0 * d / r, "deliberate_pct": 100.0 * d / r}
side = {"all": t(9, 20), "arm": t(4, 10), "cond": t(2, 4), "fn": t(3, 6)}
json.dump({"catches": True, "probes": 20, "secs": 1.0, "budget": 60, "unfinished": 0,
           "totals": {"before": side, "after": side}, "functions_total": {"before": t(1, 3), "after": t(1, 3)},
           "modules": {}, "areas": {}}, open(sys.argv[1], "w"))
PY
  run python3 "$S/checked.py" gain "$R"
  echo "$output"
  [[ $output == *"| Functions (constant return) | 3 of 6, 50.0% (+0 incidental) |"* ]]
}
