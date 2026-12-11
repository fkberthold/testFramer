"""Headless checks of the framer doc viewer.

usage: check_viewer.py <base url> <.framer dir> [<shot dir>]

The shot dir may come from VIEWER_SHOTS instead.

<base url> is the working repo root as served, such as
http://localhost:18888/. <.framer dir> is that repo's .framer, as a local
path, or as host:path to reach it with the command in VIEWER_SSH, which
takes one shell command as its argument.

It renders each doc that exists, then plants a copy of the viewer with
hostile HTML at .framer/xss-test/ and checks that nothing in it runs, with
the page's CSP on and with it bypassed. A second copy at .framer/xss-draft/
has no RECON.md, so it draws the draft RECON from planted lane files and the
progress bar from a planted progress.json. A third copy at
.framer/xss-explore/ holds a planted Explore tree (explore/tree.json and one
group chunk) with hostile text in every field, and a RECON.md whose row deep links into the
file view. It opens every Explore view there, follows that link, and
checks that nothing planted runs. A fourth copy at .framer/xss-cmd/ holds
planted picks, inbox lines, replies, gate state, change notes and a plan
with a warning (testFramer-own.165), and the
page's command controls must show them as text. Last it sends commands to
the real server's inbox: with no token, from another origin, an unknown
word and shell metacharacters must all be refused and write nothing.

With STUB_DIR set, the server's analyst is tests/ask/stub-claude.py, and
this file writes its answer: hostile HTML, two good proposals (one for a
method's mutant id) and two bad
ones. The Ask panel must show the hostile question and answer as text, two
proposal buttons, and the cost. A question without the token or from another
origin must be refused (testFramer-own.136). It removes the copies, prints
the results as JSON and exits 1 when a check failed. Set CHROME to a browser
binary when Playwright's own build won't start.
"""
import json
import os
import re
import shlex
import subprocess
import sys
import time
import urllib.parse

from playwright.sync_api import sync_playwright

BASE = sys.argv[1].rstrip("/") + "/"
FRAMER = sys.argv[2]
SHOTS = sys.argv[3] if len(sys.argv) > 3 else os.environ.get("VIEWER_SHOTS")
SSH = os.environ.get("VIEWER_SSH")
VIEWER = BASE + ".framer/viewer/"
failures = []
results = {}

# Every planted payload sets window.__pwned if it runs.
PLANT_DOC = r'''# Recon: planted

| Status | Item | Fact | Confirm |
|---|---|---|---|
| **Done** | Planted <img src=x onerror="window.__pwned=3"> row | <script>window.__pwned=4</script> | [bad](javascript:window.__pwned=5) |

- **Planted <img src=x onerror="window.__pwned=3"> row:** Note <img src=x onerror="window.__pwned=6"> <script>window.__pwned=7</script>

  Expand <img src=x onerror="window.__pwned=8"> [click](javascript:window.__pwned=9),
  [planted md](xss-test/planted.md#L5) and [planted code](xss-test/planted.py#L2-L4).

## Planted

Text <script>window.__pwned=1</script> and <img src=x onerror="window.__pwned=2"> and pwnterm.

```mermaid
flowchart LR
  a["<img src=x onerror='window.__pwned=10'>"] --> b["<a href='javascript:window.__pwned=11'>x</a>"]
```

## Terms

- **pwnterm:** <img src=x onerror="window.__pwned=12"> <script>window.__pwned=13</script>
'''

PLANT_MD = r'''# Planted md

<script>window.__pwned=21</script>

<img src=x onerror="window.__pwned=22">

Line five [js](javascript:window.__pwned=23) <svg onload="window.__pwned=24"></svg>
'''

PLANT_PY = r'''"""Doc <script>window.__pwned=31</script>
</span><img src=x onerror="window.__pwned=32">
still the docstring """
x = "<img src=x onerror='window.__pwned=33'>"  # </span></div><script>window.__pwned=34</script>
'''


# Lane files and progress.json, for the draft and the bar.
PLANT_LANE = r'''STATUS: failed <img src=x onerror="window.__pwned=41">
UPDATED: <script>window.__pwned=42</script>
LINE: [x](javascript:window.__pwned=43) <svg onload="window.__pwned=44"></svg> **bold**
---
<script>window.__pwned=47</script>
'''

PLANT_LANE_DONE = """STATUS: done
UPDATED: 14:05
LINE: MAP: planted map line
---
"""

PLANT_PROGRESS = json.dumps({
    "stage": "<img src=x onerror=window.__pwned=45>",
    "status": "<script>window.__pwned=46</script>",
    "updated": 1, "lanes_done": "<b>", "t": 5, "stop": 75,
})


# Explore data with a payload in every string the page shows. Each sets
# window.__pwned to a number from 50 up if it runs.
def pw(n):
    return f'<img src=x onerror="window.__pwned={n}"><script>window.__pwned={n + 1}</script>'


EVIL_FILE = '<img src=x onerror="window.__pwned=50">.py'
EVIL_PATH = "sut/pkg/" + EVIL_FILE
EVIL_TEST = "test_" + "x" * 3
EVIL_SRC = ('def order(n):\n    """' + pw(52) + '"""\n    if n > 5:\n        return "' + pw(54) +
            '"\n    return "ok"  # </span></div>' + pw(56) + '\n')


EVIL_GROUP = "pkg/" + pw(116)
EVIL_CHUNK = "groups/g0-0123456789.json"


def explore_data():
    """The planted tree: tree.json, and the one group chunk it names (tree/TREE.md)."""
    def tot(before, after, mb, ma):
        return {"lines": {"before": before, "harness": after, "after": after},
                "branches": {"before": [0, 2], "harness": [1, 2], "after": [1, 2]},
                "mutants": {"before": mb, "after": ma}}
    mcount = {"total": 3, "killed": 1, "survived": 2, "no_tests": 0, "other": 0,
              "survived_by_class": {pw(64): 1, "wording-only": 1}}
    totals = tot([1, 4], [3, 4], mcount, mcount)
    mut = {"id": "pkg." + pw(58), "line": 3, "operator": pw(62), "text": pw(60),
           "outcome": {"before": "survived", "harness": "survived", "after": "survived"},
           "class": {"before": pw(64), "after": pw(64)},
           "triage": {"before": None, "after": {"class": pw(64), "equivalent": "no", "why": pw(66)}},
           "killers": ["harness/test_x.py::" + EVIL_TEST]}
    quiet = dict(mut, id="pkg.m3", text=pw(118), killers=[], **{"class": {"before": "wording-only", "after": "wording-only"}},
                 triage={"before": None, "after": {"class": "wording-only", "equivalent": "no", "why": pw(120)}})
    killed = dict(mut, id="pkg.m2", line=4, outcome={"before": "survived", "harness": "killed", "after": "killed"},
                  **{"class": {"before": None, "after": None}}, triage={"before": None, "after": None})
    test = {"id": "harness/test_x.py::" + EVIL_TEST, "key": EVIL_TEST, "file": "harness/test_x.py", "name": EVIL_TEST,
            "driver": "stake 1, doc-1, " + pw(68), "proves": pw(70), "oracle": "doc-1 " + pw(72), "kind": pw(74),
            "entries": ["doc-1"], "stakes": ["stake 1"],
            "counts": {"lines": pw(76), "branches": "1", "only": "1"},
            "reruns": {"passed": "3", "run": "3", "cases": [{"name": pw(78), "runs": "3", "passed": "3", "xfail": "1"}]},
            "kills": {"kills": "1", "run": "2", "killed": ["pkg.m2", pw(80)],
                      "where": {"pkg.m2": [EVIL_PATH, 4, pw(122)]}},
            "def": [1, 3], "footprint": {EVIL_PATH: {"lines": 3, "load": 1, "beyond": 2, "only": 2}}}
    summary = {"path": EVIL_PATH, "key": EVIL_FILE, "name": EVIL_FILE, "lang": "python", "totals": totals}
    chunk = {"schema": "explore-tree/1", "kind": "group", "group": EVIL_GROUP, "files": [dict(
        summary, source=EVIL_SRC,
        functions=[{"name": pw(124), "line": 1, "end": 5, "lines": {"before": [1, 4], "harness": [3, 4], "after": [3, 4]},
                    "outline": {"mutants": [], "decisions": [{
                        "kind": "if", "line": 3, "end": 4, "head": 3, "text": "if n > 5: " + pw(132), "weak": pw(134),
                        "state": {"before": "never-ran", "harness": "ran", "after": "ran"},
                        "mutants": ["pkg." + pw(58), "pkg.m3"],
                        "arms": [
                            {"label": "then " + pw(136), "at": 3, "line": 4, "end": 4, "implicit": False, "via": "lines",
                             "state": {"before": "unreached", "harness": "taken", "after": "taken"}, "mutants": ["pkg.m2"],
                             "decisions": [{"kind": "exit", "line": 4, "end": 4, "head": 4, "text": pw(138), "weak": None,
                                            "state": {"before": "never-ran", "harness": "ran", "after": "ran"},
                                            "mutants": [], "arms": []}]},
                            {"label": pw(140), "at": 3, "line": 3, "end": 3, "implicit": True, "via": "branches",
                             "state": {"before": "unreached", "harness": "not-taken", "after": "not-taken"},
                             "mutants": [], "decisions": []}]}]}}],
        structure={"by": pw(142), "note": None},
        coverage={"before": {"lines": {"hit": [1], "miss": [3, 4, 5]}, "branches": {"3": {"covered": 0, "total": 2}}},
                  "harness": {"lines": {"hit": [1, 3, 4], "miss": [5]}, "branches": {"3": {"covered": 1, "total": 2, "missed": [5]}}},
                  "after": {"lines": {"hit": [1, 3, 4], "miss": [5]}, "branches": {"3": {"covered": 1, "total": 2, "missed": [5]}}}},
        mutants=[mut, quiet, killed], covers={EVIL_TEST: [1, 3, 4]}, load=[1],
        mentions=[{"doc": "RECON", "line": 5, "text": "| **Mutation:** | [run it](javascript:window.__pwned=93) | "
                   "[the file](viewer/index.html#explore/file/x.py/after/L3) | " + pw(92) + " |"}])]}
    index = {
        "schema": "explore-tree/1", "kind": "index", "run": pw(82), "generated": pw(84), "stage": pw(86),
        "measured": {k: True for k in ("before", "harness", "after", "covers", "reruns", "kills", "trace",
                                       "mutants_before", "mutants_after", "survivors_before", "survivors_after")},
        "reports": {k: {"format": pw(126), "when": pw(88), "lines": True, "derived": pw(90) if k == "after" else None}
                    for k in ("before", "harness", "after")},
        "project": {"name": pw(128), "totals": totals, "groups": [
            {"id": EVIL_GROUP, "name": EVIL_GROUP, "kind": "package", "lang": pw(130), "chunk": EVIL_CHUNK,
             "totals": totals, "files": [summary]}]},
        "tests": [test],
        "harness_src": {"harness/test_x.py": "def " + EVIL_TEST + "():\n    assert '" + pw(94) + "'\n"},
        "expectations": [{"id": "doc-1", "rank": 2, "tag": pw(96), "claim": pw(98), "source": pw(100),
                          "area": EVIL_PATH, "confidence": pw(102), "conflict": pw(104), "open": pw(106),
                          "stake": "stake 1", "stakes": ["stake 1", "area 1"]}],
        "stakes": {"frank": [{"id": "stake 1", "n": 1, "text": pw(108)}], "line": pw(110), "risk": [EVIL_PATH],
                   "recon": True,
                   "areas": [{"id": "area 1", "rank": 1, "title": pw(112), "text": pw(114), "files": [EVIL_PATH]}]},
        "notes": [],
    }
    return index, chunk


PLANT_EXPLORE_DOC = """# Recon: explore links

| Status | Item | Fact | Confirm |
|---|---|---|---|
| **Found** | [`planted.py`](viewer/index.html#explore/file/__FILE__/after/L3) | 25.0% | [stakes](viewer/index.html#explore/stake/stake-1) |
"""


# The page's commands (testFramer-own.128). Each payload sets __pwned to 200 up.
PLANT_PICKS = """# Picks

## intent-doc-4
Kind: intent
Q: does it refuse <img src=x onerror="window.__pwned=200"> big orders?
Terms: <script>window.__pwned=201</script>
Options: doc, code, <img src=x onerror="window.__pwned=202">
Rec: doc [claude]
Unanswered: [x](javascript:window.__pwned=203)
Pick:

## coverage
Options: a, b
Rec: a [claude]
Pick: a [default]

## intent-char-3
Kind: intent
Asked-by: framer-plan [claude]
Q: What should export write for a chat with media <img src=x onerror="window.__pwned=240">?
Need: the file names <script>window.__pwned=241</script> and where media goes
Level: e2e with a characterization oracle now <img src=x onerror="window.__pwned=242">, spec once you answer
Options: current, char
Rec: char [claude]
Pick: char [default]
"""

PLANT_INBOX = ('c1\t2026-12-04T14:05:00\tpick:intent-doc-4\t<img src=x onerror="window.__pwned=204">\n'
               'c2\t2026-12-04T14:06:00\t-\tgo\n'
               'c3\t2026-12-04T14:07:00\tbead:framer-x\taccept\n')
PLANT_STATE = ('c1\tseen\t14:05:02\t\n'
               'c1\tdone\t14:05:09\t<script>window.__pwned=205</script><img src=x onerror="window.__pwned=206">\n'
               'c2\tseen\t14:06:02\t\n')
PLANT_CMD_PROGRESS = json.dumps({
    "stage": "plan", "step": "approve", "status": "x", "updated": 1,
    "awaiting": ['<img src=x onerror="window.__pwned=207">', "framer-y"],
    "live": '<img src=x onerror="window.__pwned=207">',
    "questions": [{"id": "framer-q", "q": '<img src=x onerror="window.__pwned=224"> Which output is the oracle?'}],
    "watcher": False,
})
# The plan the go panel shows (testFramer-own.165): a short cut, with a
# warning, a skipped bead and a reserve bead, all carrying hostile text.
PLANT_PLAN = json.dumps({"nodes": [
    {"key": "run", "id": "framer-run", "title": "Run: planted", "type": "epic",
     "description": "Planted run.", "notes": 'cut: e2e+4comp <img src=x onerror="window.__pwned=230"> [frank]\nstrategy: gaps [frank]\n'
              'warning: Your cut covers less than you asked for: the e2e happy path and 3 of 4 component tests have no oracle '
              '<img src=x onerror="window.__pwned=233">'},
    {"key": "entry", "id": "framer-cap-entry", "title": "Capability: harness entry point", "labels": ["capability"], "priority": 1,
     "description": "Entry."},
    {"key": "t1", "id": "framer-unit-merge", "title": 'Unit: merge <script>window.__pwned=231</script>', "labels": ["test", "layer:unit"],
     "priority": 0, "description": "A test."},
    {"key": "r1", "id": "framer-unit-paging", "title": "Unit: paging", "labels": ["reserve", "layer:unit"], "priority": 2,
     "description": "Reserve test.\n\nReserve: rank 1, estimate 12 min"},
    {"key": "s1", "id": "framer-e2e-export", "title": 'E2E: android export <img src=x onerror="window.__pwned=232">', "labels": ["test", "layer:e2e"],
     "status": "deferred", "description": "Skipped. The e2e happy path. No doc, inv or char entry covers android export. It would take a char entry."},
]})

PLANT_CMD_BUILD = """# Build: planted

## Read queue

One merged on its checks.

| Status | Item | Merged at minute | Proves | Confirm |
|---|---|---|---|---|
| **Unread** | Orders <img src=x onerror="window.__pwned=208"> (framer-unit-orders) | 12 | x | [brief](briefs/framer-unit-orders.md) |
"""


def cmd_data():
    d, _ = explore_data()
    d["notes"] = [{"id": pw(210), "t": 12, "event": "auto", "sha": pw(212), "title": pw(214), "test": pw(216),
                   "proves": pw(218), "kills_run": True, "killed": [pw(220)], "survived": [pw(222)],
                   "module": EVIL_PATH, "coverage": {"before": 1, "after": None, "stmts": 4}}]
    return d


def sh(cmd, stdin=None):
    """Run a shell command where the .framer dir lives."""
    if SSH:
        subprocess.run([SSH, cmd], input=stdin, text=True, check=True)
    else:
        subprocess.run(["bash", "-c", cmd], input=stdin, text=True, check=True)


def fdir():
    return FRAMER.split(":", 1)[1] if SSH and ":" in FRAMER else FRAMER


def plant():
    d = shlex.quote(fdir())
    # The planted viewer sits one level down, so its docs are xss-test/../.
    # It gets its own copy of the viewer under xss-test/viewer/ and its docs
    # in xss-test/.
    sh(f"cd {d} && rm -rf xss-test && mkdir -p xss-test/xss-test && cp -r viewer xss-test/")
    sh(f"cat > {d}/xss-test/RECON.md", PLANT_DOC)
    sh(f"cat > {d}/xss-test/xss-test/planted.md", PLANT_MD)
    sh(f"cat > {d}/xss-test/xss-test/planted.py", PLANT_PY)
    sh(f"cd {d} && rm -rf xss-draft && mkdir -p xss-draft/recon && cp -r viewer xss-draft/")
    sh(f"cat > {d}/xss-draft/recon/standup.md", PLANT_LANE)
    sh(f"cat > {d}/xss-draft/recon/map.md", PLANT_LANE_DONE)
    sh(f"cat > {d}/xss-draft/progress.json", PLANT_PROGRESS)
    sh(f"cd {d} && rm -rf xss-explore && mkdir -p xss-explore && cp -r viewer xss-explore/ && mkdir -p xss-explore/viewer/explore")
    index, chunk = explore_data()
    sh(f"mkdir -p {d}/xss-explore/viewer/explore/groups")
    sh(f"cat > {d}/xss-explore/viewer/explore/tree.json", json.dumps(index))
    sh(f"cat > {d}/xss-explore/viewer/explore/{EVIL_CHUNK}", json.dumps(chunk))
    sh(f"cat > {d}/xss-explore/RECON.md", PLANT_EXPLORE_DOC.replace("__FILE__", urllib.parse.quote(EVIL_FILE, safe="")))
    sh(f"cd {d} && rm -rf xss-cmd && mkdir -p xss-cmd && cp -r viewer xss-cmd/ && mkdir -p xss-cmd/viewer/explore")
    sh(f"cat > {d}/xss-cmd/picks.md", PLANT_PICKS)
    sh(f"cat > {d}/xss-cmd/inbox.tsv", PLANT_INBOX)
    sh(f"cat > {d}/xss-cmd/inbox-state.tsv", PLANT_STATE)
    sh(f"cat > {d}/xss-cmd/progress.json", PLANT_CMD_PROGRESS)
    sh(f"cat > {d}/xss-cmd/BUILD.md", PLANT_CMD_BUILD)
    sh(f"cat > {d}/xss-cmd/plan.json", PLANT_PLAN)
    sh(f"cat > {d}/xss-cmd/viewer/explore/tree.json", json.dumps(cmd_data()))


def unplant():
    sh(f"rm -rf {shlex.quote(fdir())}/xss-test {shlex.quote(fdir())}/xss-draft {shlex.quote(fdir())}/xss-explore"
       f" {shlex.quote(fdir())}/xss-cmd")


def expect(name, ok, detail=None):
    if not ok:
        failures.append(f"{name}: {detail}")


def wait_js(page, expr, timeout=20000):
    # wait_for_function evals a string, which the page's CSP refuses.
    end = time.time() + timeout / 1000
    while time.time() < end:
        if page.evaluate(expr):
            return
        time.sleep(0.2)
    raise TimeoutError(expr)


def wait_ready(page):
    wait_js(page, "/^(loaded|updated)/.test(document.querySelector('#stamp').textContent)")
    wait_js(page, "[...document.querySelectorAll('#doc .diagram')].every(d => d.querySelector('svg, .err'))")
    page.wait_for_timeout(300)


def collect(page, log):
    page.on("console", lambda m: log.append(f"{m.type}: {m.text}"))
    page.on("pageerror", lambda e: log.append(f"pageerror: {e}"))
    page.on("dialog", lambda d: (log.append(f"DIALOG: {d.message}"), d.dismiss()))


# Each Explore view, by hash, with what must show on it.
EXPLORE_VIEWS = [
    ("map", "#explore/map", "Where do the tests reach?"),
    ("map-gain", "#explore/map/gain", "Where do the tests reach?"),
    ("group", "#explore/group/" + urllib.parse.quote(EVIL_GROUP, safe="") + "/after", "This package holds 1 file"),
    ("file", "#explore/file/" + urllib.parse.quote(EVIL_FILE, safe="") + "/after/L3", "Line 4"),
    ("file-footprint", "#explore/file/" + urllib.parse.quote(EVIL_FILE, safe="") + "/after/test/" + EVIL_TEST, ""),
    ("file-docs", "#explore/file/" + urllib.parse.quote(EVIL_FILE, safe="") + "/after", "Doc rows that name this file"),
    ("file-tree", "#explore/file/" + urllib.parse.quote(EVIL_FILE, safe="") + "/after/tree", "1 arm never taken"),
    ("tests", "#explore/tests", "What does each test do?"),
    ("test", "#explore/test/" + EVIL_TEST, "Why it exists"),
    ("stakes", "#explore/stakes", "Is this stake covered?"),
    ("stake", "#explore/stake/stake-1", "Is this stake covered?"),
]

EXPLORE_PROBE = """() => ({
  pwned: window.__pwned === undefined ? null : window.__pwned,
  scripts: document.querySelectorAll('#explore script').length,
  imgs: document.querySelectorAll('#explore img').length,
  handlerAttrs: [...document.querySelectorAll('#explore *')].filter(e => [...e.attributes].some(a => a.name.startsWith('on'))).length,
  jsLinks: [...document.querySelectorAll('#explore a')].filter(a => (a.getAttribute('href') || '').startsWith('javascript')).length,
  shownAsText: document.querySelector('#explore').textContent.includes('<img src=x onerror='),
  docHidden: document.querySelector('#doc').hidden,
  text: document.querySelector('#explore').textContent.slice(0, 4000),
  wide: document.documentElement.scrollWidth > window.innerWidth + 1,
})"""


def explore_checks(browser, bypass):
    out = {}
    ctx = browser.new_context(viewport={"width": 1280, "height": 900}, bypass_csp=bypass)
    page = ctx.new_page()
    log = []
    collect(page, log)
    base = BASE + ".framer/xss-explore/viewer/"
    page.goto(base + "#RECON")
    wait_ready(page)
    # The doc row's link opens the file view in place.
    page.locator("#doc a", has_text="planted.py").first.click()
    wait_js(page, "!document.querySelector('#explore').hidden && !!document.querySelector('#explore .filehead')")
    page.wait_for_timeout(300)
    out["deepLink"] = page.evaluate("""() => ({hash: location.hash,
      h1: (document.querySelector('#explore h1') || {}).textContent || '',
      selected: !!document.querySelector('#explore .ln.sel#L3'),
      tab: (document.querySelector('.tabs a[aria-selected=true]') || {}).textContent})""")
    expect(f"explore deep link bypassCSP={bypass}", out["deepLink"]["h1"] == EVIL_FILE and out["deepLink"]["selected"]
           and out["deepLink"]["tab"] == "Explore", out["deepLink"])
    for name, hash_, want in EXPLORE_VIEWS:
        page.goto(base + hash_)
        wait_js(page, "!document.querySelector('#explore').hidden && document.querySelector('#explore h1')")
        page.wait_for_timeout(400)
        if name == "file":
            wait_js(page, "!!document.querySelector('#explore .ln#L4')")
            page.locator("#explore .ln#L4").click()
            page.wait_for_timeout(200)
            # One collapsed row per line, with wording-only hidden and counted.
            grouped = page.evaluate("""() => ({
              rows: [...document.querySelectorAll('#explore details.mutgrp > summary .msum')].map(s => s.textContent),
              filter: (document.querySelector('#explore .filter') || {}).textContent || '',
              fns: document.querySelectorAll('#explore .fnstrip .fn').length})""")
            page.locator("#explore details.mutgrp > summary").first.click()
            page.locator("#explore .filter button").click()
            page.wait_for_timeout(300)
            grouped["shown"] = page.evaluate("[...document.querySelectorAll('#explore details.mutgrp > summary .msum')].map(s => s.textContent)")
            page.locator("#explore .filter button").click()
            page.wait_for_timeout(300)
            page.locator("#explore .ln#L4").click()
            out["grouped"] = grouped
            expect(f"explore grouped mutants bypassCSP={bypass}",
                   grouped["rows"] == ["1 mutant: 1 survived", "1 mutant: 1 killed"] and grouped["fns"] == 1
                   and "1 wording-only or equivalent survivor hidden" in grouped["filter"]
                   and grouped["shown"] == ["2 mutants: 2 survived", "1 mutant: 1 killed"], grouped)
        if name == "test":
            page.locator("#explore button", has_text="Show the whole file").click()
            page.wait_for_timeout(200)
        if name == "file-docs":
            # A doc row's markdown shows as plain text, and only a viewer route stays a link.
            docs = page.evaluate("""() => {
              const ul = [...document.querySelectorAll('#explore aside ul.note')].pop();
              return {text: ul ? ul.textContent : '', links: ul ? [...ul.querySelectorAll('a')].map(a => [a.textContent, a.getAttribute('href')]) : []};
            }""")
            out["docs"] = docs
            expect(f"explore doc rows as plain text bypassCSP={bypass}",
                   "Mutation:" in docs["text"] and "**" not in docs["text"] and "](" not in docs["text"]
                   and "run it" in docs["text"]
                   and docs["links"] == [["RECON.md:5", "#src/RECON.md/L5"], ["the file", "#explore/file/x.py/after/L3"]], docs)
        if name == "file-tree":
            wait_js(page, "!!document.querySelector('#explore .btree li.arm')")
            page.locator("#explore .btree details.mutgrp > summary").first.click()
            page.wait_for_timeout(200)
            tree = page.evaluate("""() => ({
              arms: [...document.querySelectorAll('#explore .btree li.arm')].map(a => a.className),
              rows: [...document.querySelectorAll('#explore .btree details.mutgrp > summary .msum')].map(s => s.textContent),
              weak: !!document.querySelector('#explore .btree p.weak')})""")
            out["tree"] = tree
            expect(f"explore branch tree bypassCSP={bypass}",
                   tree["arms"] == ["arm s-taken", "arm s-not-taken"] and tree["weak"]
                   and tree["rows"] == ["1 mutant: 1 survived", "1 mutant: 1 killed"], tree)
        r = page.evaluate(EXPLORE_PROBE)
        r["dialogs"] = [l for l in log if l.startswith("DIALOG")]
        ok = (r["pwned"] is None and not r["dialogs"] and r["scripts"] == 0 and r["imgs"] == 0
              and r["handlerAttrs"] == 0 and r["jsLinks"] == 0 and r["shownAsText"] and r["docHidden"]
              and want in r["text"])
        expect(f"explore {name} bypassCSP={bypass}", ok, {k: v for k, v in r.items() if k != "text"})
        out[name] = {k: v for k, v in r.items() if k != "text"}
    # Back to a doc tab: the doc shows again and Explore hides.
    page.goto(base + "#RECON")
    wait_ready(page)
    out["back"] = page.evaluate("({doc: !document.querySelector('#doc').hidden, explore: document.querySelector('#explore').hidden})")
    expect(f"explore back to docs bypassCSP={bypass}", out["back"]["doc"] and out["back"]["explore"], out["back"])
    errs = [l for l in log if l.startswith(("error", "pageerror")) and "status of 404" not in l]
    expect(f"explore console bypassCSP={bypass}", not errs, errs)
    ctx.close()
    return out


CMD_PROBE = """() => {
  const c = document.querySelector('#controls');
  return {
    pwned: window.__pwned === undefined ? null : window.__pwned,
    hidden: c.hidden,
    scripts: c.querySelectorAll('script').length,
    imgs: c.querySelectorAll('img, svg').length,
    handlerAttrs: [...c.querySelectorAll('*')].filter(e => [...e.attributes].some(a => a.name.startsWith('on'))).length,
    jsLinks: [...c.querySelectorAll('a')].filter(a => (a.getAttribute('href') || '').startsWith('javascript')).length,
    shownAsText: c.textContent.includes('<img src=x onerror='),
    picks: c.querySelectorAll('.cmd-pick').length,
    pickButtons: [...c.querySelectorAll('.cmd-pick button.cmd')].map(b => b.textContent),
    plan: !!c.querySelector('.cmd-plan button[data-cmd=go]'),
    planWarn: [...c.querySelectorAll('.cmd-plan .plan-warn')].map(e => e.textContent),
    planSummary: (c.querySelector('.cmd-plan .plan-summary') || {}).textContent || '',
    planSkipped: [...c.querySelectorAll('.cmd-plan .plan-skipped li')].map(e => e.textContent),
    planReserve: [...c.querySelectorAll('.cmd-plan .plan-reserve li')].map(e => e.textContent),
    planBeads: c.querySelectorAll('.cmd-plan .plan-beads li').length,
    // Plan questions (testFramer-own.171): each with its level and an answer.
    asks: [...c.querySelectorAll('.cmd-plan .plan-ask')].map(a => [a.dataset.pick,
      (a.querySelector('.plan-ask-q') || {}).textContent || '', (a.querySelector('.plan-ask-level') || {}).textContent || '',
      [...a.querySelectorAll('button')].map(b => b.textContent).join('|')]),
    askAbove: (() => {
      const go = c.querySelector('.cmd-plan button[data-cmd=go]');
      const a = c.querySelector('.cmd-plan .plan-ask');
      return !!go && !!a && !!(a.compareDocumentPosition(go) & Node.DOCUMENT_POSITION_FOLLOWING);
    })(),
    // Warning, summary and Skipped list all sit above the go button.
    planAbove: (() => {
      const go = c.querySelector('.cmd-plan button[data-cmd=go]');
      const xs = ['.plan-warn', '.plan-summary', '.plan-skipped'].map(q => c.querySelector('.cmd-plan ' + q));
      return !!go && xs.every(x => x && (x.compareDocumentPosition(go) & Node.DOCUMENT_POSITION_FOLLOWING));
    })(),
    gate: c.querySelectorAll('.cmd-gate button').length,
    drops: c.querySelectorAll('.cmd-gate .cmd-row[data-bead] button[data-cmd=drop]').length,
    questions: [...c.querySelectorAll('.cmd-question')].map(q => [q.dataset.bead, q.querySelectorAll('button[data-cmd=answer]').length, q.querySelectorAll('button[data-cmd=drop]').length]),
    deaf: !!c.querySelector('.cmd-deaf'),
    notes: c.querySelectorAll('.cmd-notes li').length,
    log: [...c.querySelectorAll('.cmd-log tbody tr')].map(r => r.querySelector('.cmd-state').textContent),
    replies: [...c.querySelectorAll('.cmd-log tbody tr')].map(r => r.querySelector('.cmd-reply').textContent),
    queue: document.querySelectorAll('#doc details#read-queue .cmd-inline button').length,
    wide: document.documentElement.scrollWidth > window.innerWidth + 1,
    text: c.textContent.slice(0, 3000),
  };
}"""


def cmd_checks(browser, bypass):
    out = {}
    for name, vp in (("desktop", {"width": 1280, "height": 900}), ("phone", {"width": 390, "height": 844})):
        ctx = browser.new_context(viewport=vp, bypass_csp=bypass)
        page = ctx.new_page()
        log = []
        collect(page, log)
        base = BASE + ".framer/xss-cmd/viewer/"
        for t in ("RECON", "BUILD"):
            page.goto(base + "#" + t)
            wait_ready(page)
            wait_js(page, "document.querySelectorAll('#controls .cmd-log tbody tr').length === 3")
            if t == "BUILD":
                wait_js(page, "!!document.querySelector('#controls .cmd-notes li')")
            page.wait_for_timeout(500)
            if SHOTS and not bypass:
                page.screenshot(path=f"{SHOTS}/cmd-{t.lower()}-{name}.png", full_page=True)
            r = page.evaluate(CMD_PROBE)
            r["dialogs"] = [l for l in log if l.startswith("DIALOG")]
            ok = (r["pwned"] is None and not r["dialogs"] and not r["hidden"] and r["scripts"] == 0 and r["imgs"] == 0
                  and r["handlerAttrs"] == 0 and r["jsLinks"] == 0 and r["shownAsText"] and r["plan"]
                  and r["log"] == ["sent", "saved", "done"] and not r["wide"] and not r["deaf"])
            # Where each command stands, in plain words (testFramer-6w8.3).
            replies = r["replies"]
            replies_ok = (len(replies) == 3 and replies[0] == "Sent. Not picked up yet."
                          and replies[1].startswith("Saved. The run is busy with the plan since ")
                          and replies[1].endswith(", and takes this when that finishes.")
                          and replies[2].startswith("Done: <script>")
                          and not re.search(r"(?i)terminal|alarm|watching", r["text"]))
            expect(f"cmd reply states {t} {name} bypassCSP={bypass}", replies_ok, replies)
            plan_ok = (r["planAbove"] and len(r["planWarn"]) == 1 and "covers less than you asked for" in r["planWarn"][0]
                       and "4 beads: 1 capability, 1 test, 1 reserve, 1 skipped" in r["planSummary"]
                       and "cut: e2e+4comp" in r["planSummary"]
                       and len(r["planSkipped"]) == 1 and "E2E: android export" in r["planSkipped"][0]
                       and "No doc, inv or char entry covers android export" in r["planSkipped"][0]
                       and r["planReserve"] == ["1. Unit: paging (framer-unit-paging), estimate 12 min"]
                       and r["planBeads"] == 2)
            expect(f"cmd plan {t} {name} bypassCSP={bypass}", plan_ok,
                   {k: r[k] for k in ("planAbove", "planWarn", "planSummary", "planSkipped", "planReserve", "planBeads")})
            asks = r["asks"]
            asks_ok = (r["askAbove"] and len(asks) == 1 and asks[0][0] == "intent-char-3"
                       and "for a chat with media" in asks[0][1]
                       and asks[0][2].startswith("Level: e2e with a characterization oracle now")
                       and asks[0][3] == "current|Answer")
            expect(f"cmd plan questions {t} {name} bypassCSP={bypass}", asks_ok, {k: r[k] for k in ("asks", "askAbove")})
            if t == "RECON":
                ok = ok and r["picks"] == 1 and r["pickButtons"][:2] == ["doc (rec)", "code"] and len(r["pickButtons"]) == 3
            else:
                ok = (ok and r["gate"] >= 6 and r["notes"] == 1 and r["queue"] == 2 and r["drops"] == 1
                      and r["questions"] == [["framer-q", 1, 1]])
            key = f"cmd {t} {name} bypassCSP={bypass}"
            expect(key, ok, {k: v for k, v in r.items() if k != "text"})
            out[f"{t}-{name}"] = {k: v for k, v in r.items() if k != "text"}
        # A click on a pick's option posts to this copy's inbox, which the
        # server doesn't serve, so the page says it wasn't sent.
        page.goto(base + "#RECON")
        wait_ready(page)
        wait_js(page, "!!document.querySelector('#controls .cmd-pick button')")
        page.locator("#controls .cmd-pick button", has_text="code").first.click()
        wait_js(page, "/not sent/.test(document.querySelector('#controls').textContent)")
        out[f"click-{name}"] = page.evaluate("document.querySelector('#controls .cmd-sent').textContent")
        errs = [l for l in log if l.startswith(("error", "pageerror")) and "status of 40" not in l]
        expect(f"cmd console {name} bypassCSP={bypass}", not errs, errs)
        ctx.close()
    return out


def inbox_count():
    cmd = f"cat {shlex.quote(fdir())}/inbox.tsv 2>/dev/null | wc -l"
    args = [SSH, cmd] if SSH else ["bash", "-c", cmd]
    return int(subprocess.run(args, capture_output=True, text=True, check=True).stdout.strip() or 0)


def endpoint_checks(p, browser):
    """Commands sent to the real server's inbox that must all be refused."""
    out = {}
    url = BASE + ".framer/inbox"
    before = inbox_count()
    ctx = browser.new_context()
    page = ctx.new_page()
    page.goto(VIEWER + "#RECON")
    wait_ready(page)
    # From the page itself, as its own script would send them.
    out["page"] = page.evaluate("""async (url) => {
      const token = (await (await fetch('../logs/viewer.token', {cache: 'no-store'})).text()).trim();
      const send = async (body, t) => {
        const h = {'Content-Type': 'application/json'};
        if (t) h['X-Framer-Token'] = t;
        const r = await fetch(url, {method: 'POST', headers: h, body: JSON.stringify(body)});
        return r.status;
      };
      return {
        noToken: await send({cmd: 'go'}, null),
        wrongToken: await send({cmd: 'go'}, 'x' + token),
        unknown: await send({cmd: 'rm -rf /'}, token),
        subshell: await send({cmd: 'rework $(touch pwned)'}, token),
        backtick: await send({cmd: 'ask `id`'}, token),
        semicolon: await send({cmd: 'drop a; rm b'}, token),
        pipe: await send({cmd: 'extend 5 | sh'}, token),
        pickMeta: await send({cmd: 'doc && rm x', pick: 'cut'}, token),
        badBead: await send({cmd: 'accept', bead: '../../x'}, token),
      };
    }""", url)
    want = {"noToken": 403, "wrongToken": 403, "unknown": 400, "subshell": 400, "backtick": 400, "semicolon": 400,
            "pipe": 400, "pickMeta": 400, "badBead": 400}
    expect("endpoint from the page", out["page"] == want, out["page"])
    token = page.evaluate("async () => (await (await fetch('../logs/viewer.token', {cache: 'no-store'})).text()).trim()")
    ctx.close()
    # Another site's page can't read the token, but even with it a request
    # from another origin, or with none, is refused.
    req = p.request.new_context()
    for origin in ("http://evil.example", "null", ""):
        h = {"Content-Type": "application/json", "X-Framer-Token": token}
        if origin:
            h["Origin"] = origin
        r = req.post(url, data=json.dumps({"cmd": "go"}), headers=h)
        out["origin " + (origin or "none")] = r.status
        expect("endpoint origin " + (origin or "none"), r.status == 403, r.status)
    req.dispose()
    out["inboxLines"] = [before, inbox_count()]
    expect("endpoint wrote nothing", out["inboxLines"][0] == out["inboxLines"][1], out["inboxLines"])
    return out


# The analyst's answer, planted through the stub. Each payload sets __pwned to 300 up.
ASK_ANSWER = ('m1 survived <img src=x onerror="window.__pwned=300"> because **no test** checks `5`.\n\n'
              '- <script>window.__pwned=301</script> bullet\n'
              '- [click](javascript:window.__pwned=302)\n\n'
              'PROPOSE: test m1 no test holds the boundary at 5\n'
              # A method's mutant: mutmut puts U+01C1 around the class (testFramer-own.166).
              'PROPOSE: test utility.x\u01c1IncrementalMerger\u01c1_get_json_files__mutmut_11 no test checks the exit code\n'
              'PROPOSE: test m2 <img src=x onerror="window.__pwned=303">\n'
              'PROPOSE: test ../m1 $(touch pwned)\n')
ASK_Q = 'why <img src=x onerror="window.__pwned=304"> did m1 survive?'


def ask_checks(p, browser, bypass):
    out = {}
    stub = os.environ["STUB_DIR"]
    with open(os.path.join(stub, "answer"), "w", encoding="utf-8") as f:
        f.write(ASK_ANSWER)
    for name, vp in (("desktop", {"width": 1280, "height": 900}), ("phone", {"width": 390, "height": 844})):
        ctx = browser.new_context(viewport=vp, bypass_csp=bypass)
        page = ctx.new_page()
        log = []
        collect(page, log)
        page.goto(VIEWER + "#explore/map")
        page.wait_for_timeout(500)
        page.click("#ask-open")
        page.fill("#ask textarea", ASK_Q)
        page.click("#ask button.cmd.rec")
        wait_js(page, "!!document.querySelector('#ask .ask-answer')")
        page.wait_for_timeout(300)
        if SHOTS and not bypass:
            page.screenshot(path=f"{SHOTS}/ask-planted-{name}.png", full_page=False)
        r = page.evaluate("""() => {
          const a = document.querySelector('#ask');
          return {
            pwned: window.__pwned === undefined ? null : window.__pwned,
            scripts: a.querySelectorAll('script').length,
            imgs: a.querySelectorAll('img, svg').length,
            links: a.querySelectorAll('a').length,
            handlerAttrs: [...a.querySelectorAll('*')].filter(e => [...e.attributes].some(x => x.name.startsWith('on'))).length,
            answerAsText: a.querySelector('.ask-answer').textContent.includes('<img src=x onerror='),
            questionAsText: a.querySelector('.ask-q').textContent.includes('<img src=x onerror='),
            strong: a.querySelectorAll('.ask-answer strong').length,
            code: a.querySelectorAll('.ask-answer code').length,
            bullets: a.querySelectorAll('.ask-answer li').length,
            proposals: [...a.querySelectorAll('.ask-proposal button')].map(b => b.dataset.cmd),
            from: a.querySelector('.ask-meta').textContent,
            total: a.querySelector('.ask-total').textContent,
            wide: document.documentElement.scrollWidth > window.innerWidth + 1,
          };
        }""")
        r["dialogs"] = [l for l in log if l.startswith("DIALOG")]
        ok = (r["pwned"] is None and not r["dialogs"] and r["scripts"] == 0 and r["imgs"] == 0 and r["links"] == 0
              and r["handlerAttrs"] == 0 and r["answerAsText"] and r["questionAsText"] and r["strong"] == 1
              and r["code"] == 1 and r["bullets"] == 2 and r["proposals"] == ["propose test m1 no test holds the boundary at 5",
                                    "propose test utility.x\u01c1IncrementalMerger\u01c1_get_json_files__mutmut_11 no test checks the exit code",
                                    "propose test m2 under img src=x onerror='window.__pwned=303' over"]
              and "Explore" in r["from"] and "$0.0" in r["total"] and not r["wide"])
        expect(f"ask {name} bypassCSP={bypass}", ok, r)
        out[name] = r
        # No Explore data and no ask.log yet are 404s the page expects.
        errs = [l for l in log if l.startswith(("error", "pageerror")) and "status of 404" not in l]
        expect(f"ask console {name} bypassCSP={bypass}", not errs, errs)
        ctx.close()
    # The endpoint refuses a question without the token or from another origin.
    req = p.request.new_context()
    url = BASE + ".framer/ask"
    token = req.get(BASE + ".framer/logs/viewer.token").text().strip()
    for label, h in (("no token", {}), ("other origin", {"X-Framer-Token": token, "Origin": "http://evil.example"}),
                     ("no origin", {"X-Framer-Token": token})):
        h["Content-Type"] = "application/json"
        r = req.post(url, data=json.dumps({"q": "hi"}), headers=h)
        out["endpoint " + label] = r.status
        expect("ask endpoint " + label, r.status == 403, r.status)
    req.dispose()
    return out


def open_link(page, text):
    page.locator("#doc a", has_text=text).first.click()
    wait_js(page, "document.querySelector('#source-body').children.length > 0")
    page.wait_for_timeout(400)


plant()
try:
    with sync_playwright() as p:
        chrome = os.environ.get("CHROME")
        browser = p.chromium.launch(executable_path=chrome) if chrome else p.chromium.launch()

        ctx = browser.new_context(viewport={"width": 1280, "height": 900})
        page = ctx.new_page()
        log = []
        collect(page, log)
        for name in ("RECON", "BUILD", "PRESENT"):
            page.goto(VIEWER + "#" + name)
            page.reload()
            wait_ready(page)
            info = page.evaluate("""() => ({
              h1: (document.querySelector('h1') || {}).textContent || null,
              missing: (document.querySelector('#doc') || {}).textContent.includes("isn't written yet"),
              svgs: document.querySelectorAll('.diagram svg').length,
              mermaidErrors: document.querySelectorAll('.diagram .err').length,
              rows: document.querySelectorAll('#doc tbody tr:not(.row-detail)').length,
              rowsWithNotes: document.querySelectorAll('tr.has-note').length,
              rowTips: document.querySelectorAll('tr[data-tip]').length,
              terms: document.querySelectorAll('.term').length,
            })""")
            results[name] = info
            expect(name + " mermaid", info["mermaidErrors"] == 0, info)
            expect(name + " row hovers", info["rowTips"] == 0, info)
            if SHOTS:
                page.screenshot(path=f"{SHOTS}/{name.lower()}.png", full_page=True)
            if not info["missing"] and info["rowsWithNotes"]:
                tr = page.locator("tr.has-note").first
                # The status cell holds no term, so a tip there is the row's.
                tr.locator("td").first.hover()
                page.wait_for_timeout(200)
                results[name + "-row-hover"] = page.evaluate("document.querySelector('#tip').hidden")
                expect(name + " no row hover", results[name + "-row-hover"], "a tip showed over a row")
                tr.click()
                page.wait_for_timeout(200)
                opened = page.evaluate("!!document.querySelector('tr.has-note[aria-expanded=true] + tr.row-detail:not([hidden])')")
                expect(name + " click expands", opened, "no note opened")
        # A doc not written yet is a 404 the page expects.
        results["console"] = [l for l in log if l.startswith(("error", "pageerror", "DIALOG")) and "status of 404" not in l]
        expect("console", not results["console"], results["console"])
        ctx.close()

        for bypass in (False, True):
            ctx = browser.new_context(viewport={"width": 1280, "height": 900}, bypass_csp=bypass)
            page = ctx.new_page()
            log = []
            collect(page, log)
            page.goto(BASE + ".framer/xss-test/viewer/#RECON")
            wait_ready(page)
            page.locator("#doc .term", has_text="pwnterm").first.hover()
            page.wait_for_timeout(200)
            term_text = page.evaluate("document.querySelector('#tip').textContent")
            page.locator("tr.has-note", has_text="Planted").first.click()
            page.wait_for_timeout(300)
            js_links = page.evaluate("[...document.querySelectorAll('a')].filter(a => (a.getAttribute('href') || '').startsWith('javascript')).length")
            open_link(page, "planted md")
            md_text = page.evaluate("document.querySelector('#source-body').textContent.includes('<img src=x onerror=')")
            page.click("#source-mode")
            page.wait_for_timeout(300)
            page.click("#source-close")
            open_link(page, "planted code")
            py_text = page.evaluate("document.querySelector('#source-body').textContent")
            page.wait_for_timeout(1000)
            planted = page.evaluate("""() => ({
              pwned: window.__pwned === undefined ? null : window.__pwned,
              scripts: document.querySelectorAll('#doc script, #source script, #tip script').length,
              imgsOutsideMermaid: [...document.querySelectorAll('#doc img, #source img, #tip img')].filter(i => !i.closest('.diagram svg')).length,
              handlerAttrs: [...document.querySelectorAll('#doc *, #source *, #tip *')].filter(e => [...e.attributes].some(a => a.name.startsWith('on'))).length,
              shownAsText: document.querySelector('#doc').textContent.includes('<img src=x onerror='),
            })""")
            planted.update({
                "termHoverShowsText": "<img src=x onerror=" in term_text,
                "jsLinks": js_links,
                "mdPanelShowsText": md_text,
                "pyPanelShowsText": "<script>window.__pwned=34" in py_text,
                "dialogs": [l for l in log if l.startswith("DIALOG")],
            })
            key = f"xss-bypassCSP={bypass}"
            results[key] = planted
            page.goto(BASE + ".framer/xss-draft/viewer/#RECON")
            wait_ready(page)
            wait_js(page, "!document.querySelector('#progress').hidden")
            page.wait_for_timeout(1000)
            draft = page.evaluate("""() => ({
              pwned: window.__pwned === undefined ? null : window.__pwned,
              badge: !!document.querySelector('#doc .draft-badge'),
              rows: document.querySelectorAll('#doc table.draft tbody tr').length,
              failedRows: document.querySelectorAll('#doc tr.st-bad').length,
              scripts: document.querySelectorAll('#doc script, #progress script').length,
              imgs: document.querySelectorAll('#doc img, #progress img, #doc svg, #progress svg').length,
              handlerAttrs: [...document.querySelectorAll('#doc *, #progress *')].filter(e => [...e.attributes].some(a => a.name.startsWith('on'))).length,
              jsLinks: [...document.querySelectorAll('a')].filter(a => (a.getAttribute('href') || '').startsWith('javascript')).length,
              strong: document.querySelectorAll('#doc table.draft strong').length,
              shownAsText: document.querySelector('#doc').textContent.includes('<img src=x onerror='),
              lineAsText: document.querySelector('#doc').textContent.includes('[x](javascript:'),
              barAsText: document.querySelector('#progress').textContent.includes('<img src=x onerror='),
              stale: document.querySelector('#progress').classList.contains('stale'),
            })""")
            draft["dialogs"] = [l for l in log if l.startswith("DIALOG")]
            results[f"draft-bypassCSP={bypass}"] = draft
            expect(f"draft-bypassCSP={bypass}", draft["pwned"] is None and not draft["dialogs"] and draft["badge"]
                   and draft["rows"] == 10 and draft["failedRows"] == 1 and draft["scripts"] == 0
                   and draft["imgs"] == 0 and draft["handlerAttrs"] == 0 and draft["jsLinks"] == 0
                   and draft["strong"] == 0 and draft["shownAsText"] and draft["lineAsText"]
                   and draft["barAsText"] and draft["stale"], draft)
            if SHOTS and not bypass:
                page.screenshot(path=f"{SHOTS}/draft-planted.png", full_page=True)
            expect(key, planted["pwned"] is None and not planted["dialogs"] and planted["scripts"] == 0
                   and planted["imgsOutsideMermaid"] == 0 and planted["handlerAttrs"] == 0
                   and planted["jsLinks"] == 0 and planted["shownAsText"] and planted["termHoverShowsText"]
                   and planted["mdPanelShowsText"] and planted["pyPanelShowsText"], planted)
            ctx.close()
        for bypass in (False, True):
            results[f"explore-bypassCSP={bypass}"] = explore_checks(browser, bypass)
        for bypass in (False, True):
            results[f"cmd-bypassCSP={bypass}"] = cmd_checks(browser, bypass)
        results["endpoint"] = endpoint_checks(p, browser)
        if os.environ.get("STUB_DIR"):
            for bypass in (False, True):
                results[f"ask-bypassCSP={bypass}"] = ask_checks(p, browser, bypass)
        browser.close()
finally:
    unplant()

results["failures"] = failures
print(json.dumps(results, indent=1))
sys.exit(1 if failures else 0)
