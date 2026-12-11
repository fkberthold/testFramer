#!/usr/bin/env bats
# checked.py forces each decision in the risk modules the other way, in a
# copy, and runs only the tests that took that way. A decision whose tests
# all still pass is run but unchecked (testFramer-6ew.1).

setup() {
  C="$BATS_TEST_DIRNAME/checked.py"
  R="$BATS_TEST_TMPDIR/repo"
  python3 -c 'import pytest' 2>/dev/null || skip "no pytest for python3"
  mkdir -p "$R/sut/pkg" "$R/sut/tests" "$R/harness/unit" "$R/.framer/recon"
  : > "$R/sut/pkg/__init__.py"
  cat > "$R/sut/pkg/mod.py" <<'EOF'
"""A tiny module for checked.py's tests."""


def total(xs):
    """Sum of xs."""
    s = 0
    for x in xs:
        s += x
    return s


def sign(x):
    if x > 0:
        return 1
    elif x < 0:
        return -1
    return 0


def clamp(x, lo, hi):
    return lo if x < lo else (hi if x > hi else x)


def ok(a, b):
    return bool(a > 0 or b > 0)


def unused(x):
    if x:
        return 1
    return 2


def spin(n):
    while n > 0:
        n -= 1
    return n


def parts(s):
    return s.split(",")


def first(xs):
    if not xs:
        raise ValueError("empty")
    return xs[0]


def double(x):
    return x * 2
EOF
  cat > "$R/sut/tests/test_mod.py" <<'EOF'
from pkg import mod


def test_total():
    assert mod.total([1, 2]) == 3


def test_sign_runs():
    mod.sign(5)
    mod.sign(-1)


def test_clamp():
    assert mod.clamp(5, 0, 10) == 5
    assert mod.clamp(-1, 0, 10) == 0


def test_ok():
    assert mod.ok(1, 0)


def test_spin():
    assert mod.spin(3) == 0
EOF
  # Catches of each kind (testFramer-6ew.3). parts' zero crashes test_parts_runs, an incidental catch.
  # first's arm forced false raises IndexError inside pytest.raises, a deliberate one. double's zero
  # crashes test_double_div and fails test_double_checked's assert, so it reads deliberate.
  cat > "$R/sut/tests/test_more.py" <<'EOF'
import pytest
from pkg import mod


def test_parts_runs():
    mod.parts("a,b")[1]


def test_first_empty():
    with pytest.raises(ValueError):
        mod.first([])


def test_double_div():
    1 / mod.double(2)


def test_double_checked():
    assert mod.double(3) == 6
EOF
  cat > "$R/harness/unit/test_h.py" <<'EOF'
from pkg import mod


def test_sign_checked():
    assert mod.sign(5) == 1
    assert mod.sign(-1) == -1


def test_parts():
    assert mod.parts("a,b") == ["a", "b"]
EOF
  # A second module whose result nothing checks. Its probes must never share a target with mod.py's.
  cat > "$R/sut/pkg/other.py" <<'EOF'
def half(x):
    return x / 2
EOF
  cat > "$R/sut/tests/test_other.py" <<'EOF'
from pkg import other


def test_half_runs():
    other.half(4)
EOF
  printf 'RISK: sut/pkg/mod.py, sut/pkg/other.py\n' > "$R/.framer/recon/stakes.md"
  printf 'CHECKED_PYTHON=%s\nCHECKED_JOBS=2\n' "$(command -v python3)" > "$R/.framer/run.env"
  # trace.py tests lists the harness tests git tracks.
  git -C "$R" init -q
  git -C "$R" add harness sut
  git -C "$R" -c user.email=t@t -c user.name=t commit -qm fixture
}

col() { awk -F'\t' -v id="$1" -v c="$2" 'NR == 1 { for (i = 1; i <= NF; i++) h[$i] = i; next } $1 == id { print $h[c] }' "$R/.framer/checked/results.tsv"; }

@test "probes: one row per function, arm and operand, with a stable id" {
  run python3 "$C" probes "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"sut/pkg/mod.py:sign:12:1:fn:zero"* ]]
  [[ $output == *"sut/pkg/mod.py:sign:12:1:fn:none"* ]]
  [[ $output == *"sut/pkg/mod.py:sign:13:5:arm:T"$'\t'*"	if	T	x > 0"* ]]
  [[ $output == *"sut/pkg/mod.py:sign:15:5:arm:F"$'\t'*"	elif	F	x < 0"* ]]
  [[ $output == *"sut/pkg/mod.py:clamp:21:12:arm:T"$'\t'*"	ifexp	T	x < lo"* ]]
  [[ $output == *"sut/pkg/mod.py:ok:25:17:cond:F"$'\t'*"	or	F	a > 0"* ]]
  [[ $output == *"sut/pkg/mod.py:spin:35:5:arm:T"* ]]
  [[ $output != *"spin:35:5:arm:F"* ]]
  # The for loop and the module docstring are no decisions.
  [[ $output != *"total:7"* ]]
}

@test "run: checked, unchecked and not reached, before and after the harness" {
  run python3 "$C" run "$R" --budget 120
  echo "$output"
  [ "$status" -eq 0 ]
  [ -f "$R/.framer/checked/checked.json" ]
  # The working tree's module is untouched. The copy is rewritten.
  ! grep -q framer_probe "$R/sut/pkg/mod.py"
  grep -q framer_probe "$R/.framer/checked/copy/sut/pkg/mod.py"
  # total's result is asserted, so a zero fails test_total.
  [ "$(col sut/pkg/mod.py:total:4:1:fn:zero before)" = checked ]
  # other.py comes second, so its first target follows mod.py's last. half runs and nothing checks it.
  [ "$(col sut/pkg/other.py:half:1:1:fn:zero before)" = unchecked ]
  [ "$(col sut/pkg/other.py:half:1:1:fn:zero reach_sut)" = 1 ]
  # sign runs in the suite and nothing checks it. The harness checks it.
  [ "$(col sut/pkg/mod.py:sign:12:1:fn:zero before)" = unchecked ]
  [ "$(col sut/pkg/mod.py:sign:12:1:fn:zero after)" = checked ]
  [ "$(col sut/pkg/mod.py:sign:12:1:fn:zero by_after)" = "harness/unit/test_h.py::test_sign_checked" ]
  [ "$(col sut/pkg/mod.py:sign:12:1:fn:zero reach_sut)" = 1 ]
  # No test calls unused.
  [ "$(col sut/pkg/mod.py:unused:28:1:fn:none after)" = "not reached" ]
  # ok(1, 0) never makes a > 0 false, so its false way is not reached.
  [ "$(col sut/pkg/mod.py:ok:25:17:cond:F before)" = "not reached" ]
  [ "$(col sut/pkg/mod.py:ok:25:17:cond:T before)" = checked ]
  # or stops at a > 0, so b > 0 never runs.
  [ "$(col sut/pkg/mod.py:ok:25:26:cond:T before)" = "not reached" ]
  # Skipping the while body leaves spin(3) at 3, which test_spin catches.
  [ "$(col sut/pkg/mod.py:spin:35:5:arm:T before)" = checked ]
  python3 - "$R/.framer/checked/checked.json" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["tests"]["sut"] == 10 and d["tests"]["harness"] == 2, d["tests"]
b, a = d["totals"]["before"]["all"], d["totals"]["after"]["all"]
assert a["checked"] > b["checked"], (b, a)
assert d["unfinished"] == 0
assert any(t["qual"] == "sign" and t["after"] == "deliberate" for t in d["telling"]), d["telling"]
EOF
}

@test "run: each catch is deliberate or incidental, and a deliberate one anywhere wins" {
  run python3 "$C" run "$R" --budget 120
  echo "$output"
  [ "$status" -eq 0 ]
  # An assert catches total's zero.
  [ "$(col sut/pkg/mod.py:total:4:1:fn:zero catch_before)" = deliberate ]
  [ "$(col sut/pkg/mod.py:total:4:1:fn:zero how_before)" = assert ]
  # Only an IndexError catches parts' zero in the suite. The harness's assert catches it after.
  [ "$(col sut/pkg/mod.py:parts:40:1:fn:zero before)" = checked ]
  [ "$(col sut/pkg/mod.py:parts:40:1:fn:zero catch_before)" = incidental ]
  [ "$(col sut/pkg/mod.py:parts:40:1:fn:zero how_before)" = crash:IndexError ]
  [ "$(col sut/pkg/mod.py:parts:40:1:fn:zero catch_after)" = deliberate ]
  [ "$(col sut/pkg/mod.py:parts:40:1:fn:zero by_after)" = "harness/unit/test_h.py::test_parts" ]
  # The wrong exception inside pytest.raises is that check failing.
  [ "$(col sut/pkg/mod.py:first:45:5:arm:T how_before)" = raises:IndexError ]
  [ "$(col sut/pkg/mod.py:first:45:5:arm:T catch_before)" = deliberate ]
  # No exception inside pytest.raises fails it too.
  [ "$(col sut/pkg/mod.py:first:44:1:fn:none how_before)" = assert ]
  # A crash in one test and an assert in another: deliberate.
  [ "$(col sut/pkg/mod.py:double:50:1:fn:zero catch_before)" = deliberate ]
  [ "$(col sut/pkg/mod.py:double:50:1:fn:zero by_before)" = "sut/tests/test_more.py::test_double_checked" ]
  python3 - "$R/.framer/checked/checked.json" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1]))
b, a = d["totals"]["before"]["all"], d["totals"]["after"]["all"]
for t in (b, a):
    assert t["deliberate"] + t["incidental"] == t["checked"], t
assert b["incidental"] >= 1 and a["deliberate"] > b["deliberate"], (b, a)
assert d["catches"] is True
parts = next(f for f in d["functions"] if f["qual"] == "parts")
cell = next(c for c in parts["cells"] if c["kind"] == "fn" and c["side"] == "zero")
assert (cell["before"], cell["after"]) == ("incidental", "deliberate"), cell
EOF
}

@test "run --probes: only those probes, only those tests, with each state and how" {
  O="$BATS_TEST_TMPDIR/inc/out.json"
  run python3 "$C" run "$R" --probes "sut/pkg/mod.py:sign:12:1:fn:zero,sut/pkg/mod.py:parts:40:1:fn:zero,sut/pkg/mod.py:spin:99:5:arm:T,sut/pkg/mod.py:first:44:1:fn:none" \
    --tests "harness/unit/test_h.py::test_sign_checked,sut/tests/test_more.py::test_parts_runs,sut/tests/test_more.py::test_first_empty" \
    --sut "$R/sut" --out "$O"
  echo "$output"
  [ "$status" -eq 0 ]
  ! grep -q framer_probe "$R/sut/pkg/mod.py"
  python3 - "$O" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["tests"]["harness/unit/test_h.py::test_sign_checked"]["outcome"] == "pass", d["tests"]
p = d["probes"]
assert p["sut/pkg/mod.py:sign:12:1:fn:zero"]["state"] == "deliberate", p
assert p["sut/pkg/mod.py:sign:12:1:fn:zero"]["by"] == "harness/unit/test_h.py::test_sign_checked"
assert (p["sut/pkg/mod.py:parts:40:1:fn:zero"]["state"], p["sut/pkg/mod.py:parts:40:1:fn:zero"]["how"]) == ("incidental", "crash:IndexError"), p
# No probe of that kind at line 99, and spin has one while arm, so it moved.
assert p["sut/pkg/mod.py:spin:99:5:arm:T"]["moved_to"] == "sut/pkg/mod.py:spin:35:5:arm:T", p
assert p["sut/pkg/mod.py:first:44:1:fn:none"]["state"] == "deliberate" and p["sut/pkg/mod.py:first:44:1:fn:none"]["how"] == "assert", p
PY
  # The whole measure's files are untouched.
  [ ! -f "$R/.framer/checked/checked.json" ]
}

@test "a RISK module that renders output is measured by function kind, apart from the core math" {
  printf 'import jinja2\n\n\ndef page(x):\n    if x:\n        return "<p>"\n    return ""\n\n\ndef table(xs):\n    return sum(xs)\n\n\ndef chart(ax):\n    ax.plot([1])\n    return ax\n' > "$R/sut/pkg/page.py"
  printf 'RISK: sut/pkg/mod.py, sut/pkg/other.py, sut/pkg/page.py\n' > "$R/.framer/recon/stakes.md"
  run python3 "$C" run "$R" --budget 120
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"sut/pkg/page.py renders output, imports jinja2, so its functions count by kind"* ]]
  # page holds an HTML tag, chart calls a plot, table computes a value. mod.py is the core math.
  [ "$(col sut/pkg/page.py:page:4:1:fn:zero area)" = html ]
  [ "$(col sut/pkg/page.py:table:10:1:fn:zero area)" = data ]
  [ "$(col sut/pkg/page.py:chart:14:1:fn:zero area)" = plot ]
  [ "$(col sut/pkg/mod.py:sign:12:1:fn:zero area)" = core ]
  run python3 "$C" gain "$R"
  [[ $output == *"### Checked decisions by area"* ]]
  [[ $output == *"| Core math |"* ]]
  [[ $output == *"| Rendering module, plot functions |"* ]]
  [[ $output == *'The core math alone (`mod.py`, `other.py`)'* ]]
  H="$BATS_TEST_DIRNAME"
  python3 "$H/facts.py" "$R" --print > "$BATS_TEST_TMPDIR/facts.json"
  python3 - "$BATS_TEST_TMPDIR/facts.json" <<'PY'
import json, sys
f = json.load(open(sys.argv[1]))
assert f["checked.render.page"]["value"] == "sut/pkg/page.py", f["checked.render.page"]
assert f["checked.render.page"]["why"] == "renders output, imports jinja2"
assert f["checked.areas"]["value"] == ["core", "data", "html", "plot"], f["checked.areas"]
core, every = f["checked.area.core.after.total"]["value"], f["checked.after.total"]["value"]
assert 0 < core < every, (core, every)
assert f["checked.area.core.after_deliberate_pct"]["value"] is not None
PY
  python3 "$H/facts.py" "$R" > /dev/null
  python3 "$H/report.py" render "$R" "$BATS_TEST_TMPDIR/report.html"
  P="$BATS_TEST_TMPDIR/report.html"
  sed -i 's/<abbr [^>]*>//g; s#</abbr>##g' "$P"
  grep -q 'Math decision outcomes checked on purpose' "$P"
  grep -q '<b>Core math</b>' "$P"
  grep -q '<b>page.py</b>, plot functions' "$P"
  grep -q 'Math decision outcomes checked on purpose, of those reached' "$P"
  # CHECKED_RENDER=keep counts every file as core.
  printf 'CHECKED_RENDER=keep\n' >> "$R/.framer/run.env"
  python3 "$C" run "$R" --budget 120 > /dev/null 2>&1
  [ "$(col sut/pkg/page.py:chart:14:1:fn:zero area)" = core ]
}

@test "run: a budget that runs out leaves probes not measured, never unchecked, and no probe measured fails loudly" {
  run python3 "$C" run "$R" --budget 0
  echo "$output"
  [ "$status" -eq 2 ]
  [[ $output == *"FAILED: no probe was measured"* ]]
  ! grep -qP '\tunchecked\t' "$R/.framer/checked/results.tsv" 2>/dev/null || {
    awk -F'\t' 'NR > 1 && $9 == "unchecked"' "$R/.framer/checked/results.tsv" | head -3
    false
  }
  grep -q '"not_measured": "FAILED: no probe was measured' "$R/.framer/checked/checked.json"
  python3 "$BATS_TEST_DIRNAME/facts.py" "$R" --print > "$BATS_TEST_TMPDIR/facts.json"
  python3 - "$BATS_TEST_TMPDIR/facts.json" <<'PY'
import json, sys
f = json.load(open(sys.argv[1]))
assert f["checked.state"]["value"] == "not measured" and f["checked.state"]["why"].startswith("FAILED"), f["checked.state"]
assert f["checked.after_pct"]["value"] is None
PY
}

@test "gain: prints the section from checked.json, or not measured" {
  run python3 "$C" gain "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"## Checked decisions"* ]]
  [[ $output == *"Not measured"* ]]
  python3 "$C" run "$R" --budget 120 > /dev/null 2>&1
  run python3 "$C" gain "$R"
  [[ $output == *"| Functions (constant return) |"* ]]
  [[ $output == *"| \`sut/pkg/mod.py\` |"* ]]
  [[ $output == *"\`sign\` in \`mod.py\`"* ]]
}

# Smoke run cc-smoke-1 (2026-12-11): on a JavaScript SUT the measure can't
# exist, so it says so and lets the run go on instead of stopping it.
@test "run: a SUT with no Python source is not available, with the reason, and exit 0" {
  rm "$R/sut/pkg/__init__.py" "$R/sut/pkg/mod.py"
  find "$R/sut" -name '*.py' -exec rm {} +
  mkdir -p "$R/sut/lib"
  echo 'module.exports = (x) => x' > "$R/sut/lib/a.js"
  printf 'RISK: sut/lib/a.js\n' > "$R/.framer/recon/stakes.md"
  run python3 "$C" run "$R"
  [ "$status" -eq 0 ]
  [ "$(jq -r .not_available "$R/.framer/checked/checked.json")" = language ]
  jq -r .not_measured "$R/.framer/checked/checked.json" | grep -q 'Python only'
}

@test "run: with no Python file on the RISK line, not measured and exit 3" {
  printf 'RISK: sut/pkg/data.json\n' > "$R/.framer/recon/stakes.md"
  run python3 "$C" run "$R"
  [ "$status" -eq 3 ]
  grep -q '"not_measured"' "$R/.framer/checked/checked.json"
}

@test "facts, report and Explore read checked.json and results.json" {
  python3 "$C" run "$R" --budget 120 > /dev/null 2>&1
  H="$BATS_TEST_DIRNAME"
  python3 "$H/facts.py" "$R" --print > "$BATS_TEST_TMPDIR/facts.json"
  python3 - "$BATS_TEST_TMPDIR/facts.json" <<'PY'
import json, sys
f = json.load(open(sys.argv[1]))
assert f["checked.state"]["value"] == "measured"
assert f["checked.after_pct"]["value"] > f["checked.before_pct"]["value"], (f["checked.before_pct"], f["checked.after_pct"])
assert f["checked.fn.before.unchecked"]["value"] >= 1
assert f["checked.module.mod.after.reached"]["subject"] == "sut/pkg/mod.py"
assert any(t["function"] == "sign" for t in f["checked.telling"]["value"])
# The split, per side, kind and module (testFramer-6ew.3).
assert f["checked.catches"]["value"] == "measured"
for side in ("before", "after"):
    t = {k: f[f"checked.{side}.{k}"]["value"] for k in ("deliberate", "incidental", "checked")}
    assert t["deliberate"] + t["incidental"] == t["checked"], t
    assert f[f"checked.module.mod.{side}.deliberate"]["source"] == "checked/checked.json"
    assert f[f"checked.fn.{side}.incidental"]["value"] is not None
assert f["checked.after_deliberate_pct"]["value"] > f["checked.before_deliberate_pct"]["value"]
parts = next(g for g in f["checked.functions"]["value"] if g["function"] == "parts")
assert ["incidental", "deliberate"] in [c[4:6] for c in parts["cells"]], parts
assert not any(g["function"] == "unused" for g in f["checked.functions"]["value"])
PY
  python3 "$H/facts.py" "$R" > /dev/null
  python3 "$H/report.py" render "$R" "$BATS_TEST_TMPDIR/report.html"
  P="$BATS_TEST_TMPDIR/report.html"
  sed -i 's/<abbr [^>]*>//g; s#</abbr>##g' "$P"
  grep -q '<section id="checked-decisions">' "$P"
  grep -q 'Decision outcomes checked on purpose' "$P"
  grep -q 'sign</a></code> returning a zero of its type passed all 1 of the project.s own tests that ran it, the harness checks it on purpose' "$P"
  # The start-to-finish view: a key, a before and an after bar per module, a grid per changed function.
  grep -q '<ul class="ckkey">' "$P"
  [ "$(grep -o 'class="bar" role="img"' "$P" | wc -l)" -eq 4 ]
  grep -q 'aria-label="Own tests: Checked on purpose ' "$P"
  grep -q '<code><a href="[^"]*">parts</a></code>' "$P"
  grep -q 'title="L40 returning a zero: Caught by a crash">C</span>' "$P"
  ! grep -q '<script' "$P"
  # The writer's files are not measured until they're there, then read for the page and BUILD.
  grep -q 'Tasks (beads) closed early: not measured' "$P"
  grep -q 'Code set aside: not measured' "$P"
  printf '# bead\tclosed by\tminute\nframer-unit-chk-mod-sign\tprobe sut/pkg/mod.py:sign:12:1:fn:zero by framer-unit-seed\t41\n' > "$R/.framer/superseded.tsv"
  printf '# target\tkind\twhy\nmod.unused\tno oracle\tno doc passage names it\nsut/pkg/mod.py:clamp:21:12:arm:T\tunkillable\tunkillable: both ways run the same code\n' > "$R/.framer/writer-gaps.tsv"
  mkdir -p "$R/.framer/gain"
  printf '# probe\tfile\tbead\ttest\tminute\tresult\nsut/pkg/mod.py:sign:12:1:fn:zero\tsut/pkg/mod.py\tframer-unit-seed\tharness/unit/test_h.py::test_sign_checked\t-\tcaught\n' > "$R/.framer/gain/probe-kills.tsv"
  python3 "$H/facts.py" "$R" > /dev/null
  python3 - "$R/.framer/docs/facts.json" "$H" "$R" <<'PY'
import json, sys
f = json.load(open(sys.argv[1]))
assert f["writer.superseded.count"]["value"] == 1 and f["writer.superseded"]["value"][0]["closed_by"].startswith("probe ")
assert (f["writer.gaps.no_oracle"]["value"], f["writer.gaps.unkillable"]["value"]) == (1, 1)
assert f["writer.kills.count"]["value"] == 1
sys.path.insert(0, sys.argv[2])
import docs_layout
lines = docs_layout.b_build_writer(docs_layout.Ctx(sys.argv[3], "BUILD"))
text = "\n".join(lines)
assert "Beads closed early, since other merges covered their code: 1. Code decisions set aside with no test: 2." in text, text
assert "| **Skipped** | `mod.unused` | set aside, no doc says what the value should be | [writer-gaps.tsv](writer-gaps.tsv#L2) |" in text, text
assert "- **`mod.unused`:** Not measured, with no test written for it: no doc passage names it." in text, text
PY
  python3 "$H/report.py" render "$R" "$P"
  sed -i 's/<abbr [^>]*>//g; s#</abbr>##g' "$P"
  grep -q '<code>framer-unit-chk-mod-sign</code>' "$P"
  grep -q 'No doc says what the value should be: 1. No test can catch it: 1.' "$P"
  grep -q 'Forced changes (probes) a merged test caught with its own check: 1.' "$P"
  # A checked.json from before the split says not measured, never 0.
  python3 - "$R/.framer/checked/checked.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
d.pop("catches")
json.dump(d, open(sys.argv[1], "w"))
PY
  python3 "$H/facts.py" "$R" --print > "$BATS_TEST_TMPDIR/facts-old.json"
  python3 - "$BATS_TEST_TMPDIR/facts-old.json" <<'PY'
import json, sys
f = json.load(open(sys.argv[1]))
assert f["checked.before.deliberate"]["value"] is None and f["checked.before.deliberate"]["why"], f["checked.before.deliberate"]
assert f["checked.functions"]["value"] is None
assert f["checked.before.checked"]["value"] is not None
PY
  python3 "$H/facts.py" "$R" > /dev/null
  python3 "$H/report.py" render "$R" "$P"
  grep -q 'The start-to-finish view is not measured' "$P"
  grep -q 'Decision outcomes checked on purpose</div><div class="v">not measured' "$P"
  python3 - "$H" "$R" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import explore
rows = explore.checked_rows(explore.Run(sys.argv[2]))["sut/pkg/mod.py"]
arm = lambda label, at, ds=(): {"label": label, "at": at, "decisions": list(ds)}
fns = [{"name": "sign", "line": 12, "end": 17, "outline": {"decisions": [
    {"arms": [arm("then", 13), arm("elif", 15), arm("no else", 15)]}]}}]
explore.attach_checked(fns, rows, True)
a = fns[0]["outline"]["decisions"][0]["arms"]
assert a[0]["checked"]["before"] == "unchecked" and a[0]["checked"]["after"] == "deliberate", a[0]
assert a[0]["checked"]["by"] == "harness/unit/test_h.py::test_sign_checked"
assert a[2]["checked"]["before"] == "not reached", a[2]
assert fns[0]["checked"]["fn"]["zero"]["after"] == "deliberate"
parts = explore.checked_rows(explore.Run(sys.argv[2]))["sut/pkg/mod.py"]
pfn = [{"name": "parts", "line": 40, "end": 41, "outline": {"decisions": []}}]
explore.attach_checked(pfn, parts, True)
z = pfn[0]["checked"]["fn"]["zero"]
assert (z["before"], z["after"], z["how_before"]) == ("incidental", "deliberate", "crash:IndexError"), z
explore.attach_checked(fns, None, False)
assert "checked" not in fns[0]
PY
}

# A SUT whose only tests are doctests. dmod.py's lines are fixed: the probe ids below name them.
doctest_sut() {
  D="$BATS_TEST_TMPDIR/dt"
  mkdir -p "$D/sut/dpkg" "$D/.framer/recon"
  : > "$D/sut/dpkg/__init__.py"
  cat > "$D/sut/dpkg/dmod.py" <<'EOF'
def price(x):
    """
    >>> price(2)
    4
    """
    return x * 2


def name(s):
    """
    >>> len(name('ab'))
    2
    """
    return s.upper()


def pick(x):
    """
    >>> pick(-1)
    Traceback (most recent call last):
    ...
    ValueError: negative
    """
    if x < 0:
        raise ValueError("negative")
    return x
EOF
  printf 'RISK: sut/dpkg/dmod.py\n' > "$D/.framer/recon/stakes.md"
  printf 'CHECKED_PYTHON=%s\nCHECKED_JOBS=2\n' "$(command -v python3)" > "$D/.framer/run.env"
}

dcol() { awk -F'\t' -v id="$1" -v c="$2" 'NR == 1 { for (i = 1; i <= NF; i++) h[$i] = i; next } $1 == id { print $h[c] }' "$D/.framer/checked/results.tsv"; }

@test "run: a doctest's wrong output is a deliberate catch, an exception it didn't expect a crash" {
  doctest_sut
  printf 'CHECKED_SUT_TESTS="--doctest-modules dpkg"\n' >> "$D/.framer/run.env"
  run python3 "$C" run "$D" --sut-only --budget 120
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"recorded 3 tests"* ]]
  # price's zero prints 0 where the doctest wants 4.
  [ "$(dcol sut/dpkg/dmod.py:price:1:1:fn:zero how_before)" = doctest ]
  [ "$(dcol sut/dpkg/dmod.py:price:1:1:fn:zero catch_before)" = deliberate ]
  # name's none makes len(None) raise a TypeError the doctest didn't expect.
  [ "$(dcol sut/dpkg/dmod.py:name:9:1:fn:none how_before)" = crash:TypeError ]
  [ "$(dcol sut/dpkg/dmod.py:name:9:1:fn:none catch_before)" = incidental ]
  # pick's arm forced false skips the ValueError the doctest expects. A missing exception is a check.
  [ "$(dcol sut/dpkg/dmod.py:pick:24:5:arm:T how_before)" = doctest ]
  [ "$(dcol sut/dpkg/dmod.py:pick:24:5:arm:T catch_before)" = deliberate ]
}

@test "run: with no CHECKED_SUT_TESTS, the suite takes recon's doctest flags and paths" {
  doctest_sut
  printf 'RUN: python -m pytest -q --doctest-modules dpkg --cov=dpkg --cov-branch\n' > "$D/.framer/recon/coverage.md"
  run python3 "$C" run "$D" --sut-only --budget 120
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"runs with --doctest-modules dpkg"* ]]
  [[ $output == *"recorded 3 tests"* ]]
  [ "$(dcol sut/dpkg/dmod.py:price:1:1:fn:zero catch_before)" = deliberate ]
}

@test "run: a SUT with no tests is measured, every probe not reached and 0 checked" {
  doctest_sut
  run python3 "$C" run "$D" --sut-only --budget 120
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"the SUT has no tests"* ]]
  [[ $output != *"NOT MEASURED"* ]]
  [ "$(dcol sut/dpkg/dmod.py:price:1:1:fn:zero before)" = "not reached" ]
  python3 - "$D/.framer/checked/checked.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert "not_measured" not in d, d.get("not_measured")
b = d["totals"]["before"]["all"]
assert b["checked"] == 0 and b["reached"] == 0, b
assert d["tests"]["sut"] == 0, d["tests"]
PY
  run python3 "$C" gain "$D"
  [ "$status" -eq 0 ]
  [[ $output == *"Before, the SUT has no tests, so none of its 8 decision outcomes is checked."* ]]
}

@test "run: a python with no pytest gets it in the measure's own deps folder, never the SUT's venv" {
  doctest_sut
  V="$BATS_TEST_TMPDIR/v"
  python3 -m venv --without-pip "$V"
  ! "$V/bin/python" -c 'import pytest' 2> /dev/null
  # The stand-in install points the folder at this python3's pytest, so the test needs no network.
  site=$(python3 -c 'import os, pytest; print(os.path.dirname(os.path.dirname(pytest.__file__)))')
  printf '#!/usr/bin/env bash\nprintf "import sys; sys.path.append(\x27%%s\x27)\\n" "%s" > "$1/sitecustomize.py"\n' "$site" > "$BATS_TEST_TMPDIR/deps.sh"
  chmod +x "$BATS_TEST_TMPDIR/deps.sh"
  printf 'CHECKED_PYTHON=%s\nCHECKED_DEPS=%s\nCHECKED_SUT_TESTS="--doctest-modules dpkg"\n' "$V/bin/python" "$BATS_TEST_TMPDIR/deps.sh" >> "$D/.framer/run.env"
  run python3 "$C" run "$D" --sut-only --budget 120
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"has no pytest, so pytest went in .framer/logs/checked/deps"* ]]
  [[ $output == *"recorded 3 tests"* ]]
  [ -f "$D/.framer/logs/checked/deps/sitecustomize.py" ]
  ! "$V/bin/python" -c 'import pytest' 2> /dev/null
}

# Smoke run py-smoke-1 (humanize) sets filterwarnings = ["error"]. pytest's
# warning that it can't rewrite the already imported framer_probe became an
# exception, the record run wrote nothing, and the run stopped at the plan.
@test "run: a project whose pytest turns warnings into errors still records and checks" {
  printf '[tool.pytest.ini_options]\nfilterwarnings = ["error"]\n' > "$R/sut/pyproject.toml"
  git -C "$R" add sut/pyproject.toml
  git -C "$R" -c user.email=t@t -c user.name=t commit -qm strict
  run python3 "$C" run "$R" --budget 120
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output != *"NOT MEASURED"* ]]
  [ "$(col sut/pkg/mod.py:total:4:1:fn:zero before)" = checked ]
}
