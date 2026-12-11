---
name: framer-plan
context: fork
model: opus
effort: low
description: Turns Frank's picks, the recon report and the expectations into the run's bead graph, capabilities first, then tests, then a ranked reserve and skipped work. Use only when framer-run directs it.
---

# framer-plan

You turn the picks into the bead graph that workers build from. Interviewers
will read this graph to judge whether Frank can find the problems in his own
work. Every bead says what it proves, why it's there, and what it leaves out.

## Write for interviewers

A description costs the same to write well or badly. Worthless:

> billing tests

Worth a lot:

> Skipped. Component tests on the billing module. The three API tests already
> traverse these paths, and the residual risk is allocation arithmetic, which
> wants property-based tests we don't have time to do properly. If I had
> another two hours this is where they'd go.

Name the behavior, the stake it covers and the evidence for the choice. Give
counts, not adjectives. Tag anything you inferred `[claude]`.

## 1. Find the stage

Each Bash call starts a fresh shell, so every snippet here sets `ROOT` first.

```bash
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
cd "$ROOT"
bd show framer-run >/dev/null 2>&1 && echo "plan exists"
grep -c '^Pick:[[:space:]]*$' .framer/picks.md
```

Then check both measures. A run whose mutation run scored no mutant, or
whose checked decisions measured no probe, has no measure of what its tests
check, so the plan waits until both have values [frank 2026-12-08]
(testFramer-6ew.5). `--run` runs checked.py first when it hasn't measured.

```bash measures
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-run/framer.sh" measures --run
```

On a `WAIT:` line (exit 3), the checked decisions baseline is running
detached, outside this session, so no time limit stops it. Draft nothing
yet. Wait with one capped loop of at most 9 minutes, then run the measures
block again, until it prints `measures: ok` or a `STOP:` line. Tell Frank
the minutes so far each time.

On any `STOP:` line, draft nothing. Tell Frank each line, and that the
plan waits until it's fixed or until he skips its block on the page.
Return to framer-run. The status line and the page say the same. A measure
whose block he skipped doesn't stop the plan: `measures: ok` names it as
not measured, skipped by the user, and the plan and the reports say so. In
smoke run py-smoke-1 a failed mutmut run left the plan no way forward
(testFramer-2fw).

If it prints `plan exists`, stop and return to framer-run. After Frank's
`edit`, framer-run has already deleted the graph with `framer.sh unplan`, so
you plan again from `.framer/plan.json` and apply every line in
`.framer/plan-edits.md`. If the count is
above 0, picks are still open, so write a draft. Use each open key's `Rec:` as
its pick, do steps 2 to 6, and stop before step 7. If the count is 0, plan for
real. Treat an earlier draft in `.framer/plan.json` as a starting point and
revise it against every pick.

## 2. Read

- `.framer/picks.md`: every `Pick:`, which beats its `Rec:`. A `[default]` pick counts like Frank's
- `.framer/report.md`: CUT LINE, STAKES, HOLES, LAYERS LIVE
- `.framer/expectations.md`: the only source of oracle IDs
- `.framer/RECON.md`, section `What does the stakeholder mean?`: per risk area, each behavior's intent, confidence and kind (spec, characterization or intent pick)
- `.framer/RECON.md`, section `From history`: past fixes and open bug reports, each with its entry
- `.framer/stakes.md`: Frank's lines, all `[frank]`
- `.framer/plan-edits.md`: Frank's edits at the approval pause, all `[frank]`. Each one beats your own choice, and a later one beats an earlier one. A pick still beats an edit unless the edit names the pick.
- `.framer/run.env`: `LINE_BUDGET`, the default diff size per bead
- `.framer/recon/*.md`: evidence when a choice needs it
- `.framer/profiles/<tool>.md`: file layout for each picked tool
- the `strategy` pick in `picks.md`, `risk` or `gaps`. With no block, plan as `risk`. A `[default]` strategy counts the same as Frank's pick.

Then write the ranked gaps in the risk modules. It reads the stakes lane's
`RISK:` line, the surviving mutants in `.framer/gain/mutants-before.tsv`
from whatever modules the mutation run finished, and the uncovered lines in
`.framer/gain/before.tsv`. Within a risk directory, files go in the
history rank of `.framer/recon/hotspots.tsv`. Rerun it on every pass, since
the mutation run may have finished more modules since the draft.

```bash
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-plan/gaps.sh" "$ROOT/.framer" > "$ROOT/.framer/gaps.tsv"; cat "$ROOT/.framer/gaps.tsv"; head -3 "$ROOT/.framer/recon/mutation.md" 2>/dev/null
```

With no `RISK:` line it prints an error. Remove the empty `gaps.tsv` and
plan as `risk`.

## 3. Capabilities

Every setup, teardown and shared client is a capability bead. Workers never
write their own. Only the orchestrator creates capability beads, and you run
inside it.

1. Add `framer-cap-entry` first. It copies the harness template into
   `harness/` and makes `harness/run` work. Every other bead depends on it.
   Its Files list every file in `.framer/templates/harness/`, dotfiles too:
   `harness/run, harness/README.md, harness/.gitignore`. check-plan holds it.
2. List what the tests in step 4 need to start, feed and clean the SUT.
   The candidates follow the first word of SUT SHAPE in `report.md`:
   - service: SUT lifecycle, API client, auth, seed and cleanup
   - library: generators for the public types, and loaders for sample data
   - CLI: a build-and-invoke runner with a temp dir per call, and input files

   Create only the ones a planned test needs and the SUT has. Lifecycle
   follows the `standup` and `isolation` picks. Cleanup follows the
   `cleanup` default in `picks.md`. A CLI runner returns exit code, stdout, stderr and the
   files written, so tests never call the binary themselves.
   Name each by its job, 4 or more characters, as in `framer-cap-lifecycle`.
   check-plan rejects a 3-character slug such as `sut`.
3. Give each layer with two or more test beads a runner capability,
   `framer-cap-<layer>-runner`. It owns `harness/<layer>/run` and the tool's
   config files, each listed by name. Its Verify holds `harness/README.md`'s
   rule that a layer with no tests exits 0. A layer with one test bead lets
   that bead own `harness/<layer>/`.
   The runner also provides the layer's one pattern test, the shape every
   test bead in the layer copies, and names its file on `Provides:`, as in
   `Provides: harness/api/run, harness/api/test_pattern.py (copy this)`.
   One pattern per layer keeps each test bead small and the same shape, so
   Frank can read a test from its brief and key lines.
4. Give each job one owner. Two beads that start the SUT, or create the same
   data, are duplicate setup. Merge them.
5. Put capability code under `harness/support/<name>/`.
   A capability that builds data the SUT reads, such as a database, an
   export or a file tree, is sized for the kinds of data the risk modules
   read, not for its first test (testFramer-28x). List them:

   ```bash
   python3 "$ROOT/.claude/skills/framer-run/starved.py" shapes "$ROOT" > "$ROOT/.framer/data-shapes.tsv"; head -24 "$ROOT/.framer/data-shapes.tsv"
   ```

   Each row is one kind: rows of the named tables, or a row field the code
   branches on, with the statements behind it. Its last column says whether
   the SUT's own suite runs it. The builder's `Provides:` line names a way
   to add each kind a planned test's module reads, with defaults that write
   the plain case. Give it a `Budget:` line when that breadth needs one. In
   run 12, android_db wrote text messages only, so no media, vCard, call,
   reaction, group or system code ran. One extension later reached 148
   more statements of android_handler.py.
6. Each capability depends on `framer-cap-entry` alone. Add an edge to
   another capability only when its code calls that capability's code, and
   name the call on a `Calls:` line, as in
   `Calls: framer-cap-lifecycle sut_url()`. Reading a variable that another
   capability's `env.sh` exports isn't a call, since `harness/run` sources
   every `env.sh` before a layer runs. A layer runner whose config loads
   another capability's fixture makes a call. Give it that edge and a line
   such as `Calls: framer-cap-lifecycle sut fixture`. The runner rule is
   provisional [frank] until rehearsals measure what the wait costs. Each
   edge costs a worker pass and a gate read before anything behind it can
   start.
7. The harness installs the SUT's declared dependencies as its manifest or
   lockfile declares them, dev groups included. Never remove, replace or
   block one, in a bead or its acceptance criteria. A report `NOTE:` on an
   unusual name is Frank's to act on, so plan as if it weren't there.

```
<1 to 3 sentences: what tests get from this and why it's shared.>

Provides: <each function or fixture, with its one-line contract>
Calls: <only with an edge to a capability besides framer-cap-entry: its id and the code called>
Files: harness/support/auth/
Verify: <the second route that confirms setup worked, or "none exists">
Budget: <only to override LINE_BUDGET: diff lines this bead should stay under>
```

## 4. Tests

1. Take layers and depth from the `cut` pick. Within a layer, cover STAKES
   first, then HOLES.
2. Make one bead per behavior worth proving. Its ID is
   `framer-<layer>-<slug>`, with a slug of 4 or more characters. Labels are
   `test` and `layer:<layer>`. Priority is 2, or 3 when the blast radius is low.
3. Write `Driver:`, `Oracle:` and `Kind:` from the stakeholder section of
   RECON.md, so the worker's provenance block traces to it. Tests assert
   what the stakeholder meant, never the code as written.
   - `Oracle:` cites the highest-rank entries that back the test: `dict`
     1, `doc` 2, `inv` 3, `char` 4. Never cite an entry with `Open:`, or one
     a later entry supersedes. A docstring entry has
     `Source: docstring <path>:<line>`. A unit or component bead cites it
     and its docstring, as `Oracle: doc-14, docstring <path>:<line>`, so
     the worker writes the test contract first (testFramer-own.124). The
     entry may be the Driver too.
   - `Kind: spec` when the row says spec: intent found, and a `dict`, `doc`
     or `inv` entry on `Oracle:`.
   - `Kind: characterization` when the row says characterization: only
     `char` entries back it. Say "characterization" in the title too.
   - `Driver:` says why the test exists, comma separated: `stake <n>`
     (Frank's nth stakes line), an entry id, `hole <path>:<lines>`,
     `survivor <mutant id>`, `hotspot <path>`, or `pick intent-<id>`.
     check-plan and the gate's provenance check accept these forms only.
   An entry with an `intent-<id>` pick follows it. With `doc`, the test
   holds the entry's Claim. With `code`, it holds what the Conflict line
   says the code does, and its prose names the pick. With `current` or the
   other reading, Frank stated the intent: `Kind: spec`, Oracle the entry,
   and `pick intent-<id>` on Driver. With `ask`, no test pins the behavior
   until Frank settles it, and the run bead's notes list the entry as
   open. A conflict with no pick holds the Claim, as the oracle order says.
   A case that holds the doc against a known bug fails today. Its
   acceptance says it uses the layer's strict expected-failure marker, with
   the entry id and "real bug" in the reason, so `harness/run` still exits
   0 and the case fails once the bug is fixed. Never write that it isn't
   marked. Plain failures fail every later gate's suite run.
   The history lane's entries, `doc-1001` and up, are targets like any doc
   entry, with no question for Frank (testFramer-6w8.12). A
   `Regression:` entry is a past fix: the test holds its Claim, Oracle the
   entry, `Kind: spec`, and the title says "regression". Plan the fixes that
   came with no test first, in the order of `.framer/recon/history.tsv`. A
   `Known-bug:` entry is an open bug report: its test asserts the Claim with
   the strict expected-failure marker and the entry id and "real bug" in
   the reason, as above. An entry with `Conflict:` follows the conflict
   rules above.
   RECON.md's `From history` section lists them.
4. List only the files this bead writes. Black-box tests go under
   `harness/<layer>/`. Tests that must build with the SUT go at the SUT's own
   test paths in `sut/`. The gate passes a `sut/` path only under a
   `SUT_TEST_PATHS` prefix in run.env. Name files the way the tool's profile does.
5. Depend on `framer-cap-entry` and on each capability the test uses. Never
   depend on another test.
6. Plan one test that needs only `framer-cap-entry` and one capability, so a
   test can start after two merges. `framer-e2e` on the lifecycle is often
   that test. So is the only test in a layer, since it owns its own runner.
   Give that test and each capability it waits on priority 0, and no other
   bead. Dispatch takes the top of `bd ready`, and bd breaks a priority tie
   by ID, so name order would pick otherwise. The gate holds other reads
   while a priority 0 capability is still being written, so the second
   merge is the one the first test needs.
7. Write `Proof:` as the break the worker will make to show the test fails.
8. Add `framer-e2e` if `.framer/expectations.md` has `dict` entries and
   `bd show framer-e2e` fails. Cite every current `dict` entry in step order.
   Labels are `test` and `layer:e2e`, Files `harness/e2e/`, and priority 1,
   or 0 when it's the first test (item 6). With no
   `dict` entries, leave it out and tell Frank dictation is still open.

```
<1 to 3 sentences for interviewers: what this proves and which stake it covers.>

Driver: stake 1, doc-12
Oracle: dict-2, doc-12
Kind: spec
Files: harness/api/test_orders.py, harness/api/data/orders.json
Verify: <only when a capability makes the same call, see below>
Target: <only for a gap test: the gaps.tsv targets it covers>
Proof: <how the worker will show the test fails when the behavior breaks>
Budget: <only to override LINE_BUDGET: diff lines this bead should stay under>
Reserve: <only for a reserve bead: rank 1, estimate 12 min>
```

### Completeness share

Stakes pick most tests, but not all of them. In demo-qs-1 the plan followed
the stakes and never targeted the 39 functions whose result no test
checked. So `COMPLETENESS_SHARE` percent of the test and reserve beads
(default 30, 60 in an unclocked run) target checked-decision gaps and
survivors, whatever the stakes say [frank 2026-12-08]. check-plan fails a
plan under the share. The share is a floor the script checks, never a count
to fill. Draft those beads with the script, never by hand:

```bash completeness
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
mkdir -p "$ROOT/.framer/beads/writer/plan"; bd list --all --limit 0 --json > "$ROOT/.framer/beads/writer/plan/beads.json" 2>/dev/null || echo '[]' > "$ROOT/.framer/beads/writer/plan/beads.json"
python3 "$ROOT/.claude/skills/framer-run/writer.py" pick "$ROOT" "$ROOT/.framer/beads/writer/plan/beads.json" "$(sed -n 's/^PLAN_MAX_BEADS=//p' "$ROOT/.framer/run.env" | tail -1 | grep . || echo 20)" 0 "$ROOT/.framer/beads/writer/plan"; cat "$ROOT/.framer/beads/writer/plan/log.txt"
```

Every bead names its targets: probe ids, survivor ids, or doc entries no
test checks. No target, no bead. A target with no oracle goes to
`.framer/writer-gaps.tsv`, a question for Frank or a doc gap, never a
test. Draft one bead per related group of open targets, and stop when
none are left. Copy writer.py's nodes from `beads/writer/plan/graph.json`
into plan.json, best first, while they fit under `PLAN_MAX_BEADS`. Refill
drafts the rest as workers free up. Give each a key of yours, an edge to `run` and
one to `entry`, and keep its labels. Append `beads/writer/plan/entries.md`
to `.framer/expectations.md` before check-plan. A survivor bead from a
`Driver: survivor` line counts too.

### Cut items with no oracle

Never drop a cut item for lack of an entry. Keep it on a `char` entry from
a real run, ask Frank for the intent, and say what level you deliver now.
The build doesn't wait for his answer (testFramer-own.171). In run 9 the
plan dropped the e2e happy path and 3 of 4 component tests this way, and
one replan wrote the two char entries that kept them in 5 minutes.

1. Write the char entry. Build the smallest input the behavior needs, run
   the SUT's code on it in the repo's stood-up environment, and record what
   it did. Keep the script and its output under
   `.framer/logs/plan/char-<n>/`, never under `harness/` or `sut/`. Take
   the next free char number from `expectations.md` and append the entry
   in that file's format, plus a `Ran:` line with the command, the exit
   code, the lines that matter and the log path. `Confidence: none` says
   what you searched. Give each run 5 minutes at most.
2. Plan the test on it, as step 4 says for a char oracle: Kind
   characterization, Oracle the new entry, and "characterization" in the
   title. A Driver is a stake, hole or hotspot, never the char entry.
3. Ask Frank one intent question per entry, as a block at the end of
   `.framer/picks.md` with the key `intent-<entry id>`. Use the intent
   decision brief from that file's format, plus three lines:
   - `Asked-by: framer-plan [claude]`
   - `Need:` the exact facts you lack, such as which files export writes for a chat with media
   - `Level:` what you deliver now, then after his answer

   Write `Level:` as in `e2e with a characterization oracle now (char-3),
   spec once you answer`. The Q names one behavior in plain words, as in
   "What should Android export produce for a chat with media?". Options
   are `current` and `char`. `current` says char-N's recorded behavior is
   what he means. `char` leaves it characterization. A longer answer
   states the intent in his words. `Rec: char [claude]`, and the last line
   is `Pick: char [default]`, so the stage moves on and the build starts.
   Write the block with one `cat >>` heredoc, since framer-run writes the
   same file. On a replan, an entry and a block an earlier pass wrote stay
   as they are, so never write them twice.
4. When you can't run the code in 5 minutes, such as when it needs a
   capability the plan lacks, the item goes to Skipped. Still ask, with
   the key `intent-gap-<slug>` and `Level: skipped now, <layer> spec once
   you answer`, and add a `warning:` line for it.

check-plan holds each block that has `Asked-by: framer-plan` or a `Level:`
line: it needs a Level, its entry must exist, and a planned or reserve test
must cite the entry. A test can't name the pick on Driver until Frank
answers it. The go panel shows each question with its Level and an answer
box. His answer goes to framer-run as a pick, and `upgrade.sh` turns each
test on that entry to Kind spec (see framer-run's Frank's page).

### Line budget

Frank reads every capability whole and every test through its brief and
key lines, inside the build. So size each bead to what he can read.
`LINE_BUDGET` in `run.env` is the default, counted as added plus deleted
diff lines. A bead that needs more says so on a `Budget:` line, such as a
lifecycle capability with `Budget: 250`. Split a bead you'd budget past
twice the default. A test copied from its layer's pattern rarely needs a
`Budget:` line. The gate flags a diff more than twice its budget.

### Shared calls share failures

Suppose the seed capability creates orders through `POST /orders`, and a test
covers `POST /orders`. If the endpoint drops the quantity and `GET /orders`
fills in a default, the test and the seed both pass. So a test of any call a
capability makes for setup or teardown must check the effect through another
route. Give it a line such as `Verify: orders table row, not GET /orders`. If
no other route exists, write
`Verify: none exists, framer-cap-seed calls POST /orders too.` Repeat the
requirement in the bead's `acceptance_criteria`.

### Gap tests

Under `strategy: gaps` the suite is mature, so its gaps in the risk modules
come before general risk-area tests. Turn the top rows of `gaps.tsv` into
test beads.

1. Read each target's code. A `survived` row is a line the suite runs but
   never checks: name the mutation and why it matters, as in "`retry.py:96`
   can pass None for the exception, and no test fails. A strategy with
   `retry_exceptions` set would then never retry."
2. Group targets one behavior covers into one bead. Skip a target whose
   mutation changes no behavior, such as log text, and say so in the run
   bead's notes.
3. Give each a `Target:` line citing its targets as in `gaps.tsv`, comma
   separated, such as `Target: sut/app/retry.py:96, sut/app/retry.py:200`.
   check-plan holds every target against `gaps.tsv`.
4. Priority 1, so dispatch takes them ahead of general tests at 2. The
   first test keeps priority 0.
5. Plan a bead for the top target, or a skipped bead that says why not.
   check-plan fails a gaps plan that leaves it out.
6. The `Proof:` for a survivor is that mutation: apply it, watch the new
   test fail, revert.
7. Cite oracle entries as for any test. A target with no entry behind it
   becomes a bead only when a `doc` or `inv` entry states the behavior.
   Otherwise fold it into a bead that has one, or skip it with why.

Under `strategy: risk`, plan top down as above: the E2E happy path, then API
and component tests where the blast radius is biggest. Rows of `gaps.tsv`
steer which risk areas get tests. A test may cite them on a `Target:` line,
and none has to.

## 5. Reserve and skipped work

### Reserve

A build that finishes early pulls from the reserve without asking Frank, so
plan the reserve as carefully as the cut. Each test the cut leaves out that
fits one bead and needs only capabilities in the plan becomes a reserve
bead: a complete test bead, written as in step 4, that a worker could start
the moment it's pulled.

1. Same ID form, Driver, Oracle, Kind, Files and Proof as a planned test. check-plan holds it to the same rules.
2. Labels `reserve` and `layer:<layer>`, never `test`. framer.sh adds `test` when it pulls the bead, and until then dispatch can't take it.
3. Status open, priority 2, or 3 when the blast radius is low. Never 0.
4. Depend on `framer-cap-entry` and on each planned capability it uses. Never on a deferred bead or another reserve bead.
5. Rank by stake, then risk: a stake Frank named first, then a survivor or hole in a risk module, then the rest. Rank 1 is pulled first.
6. Estimate the minutes from claim to merge, less Frank's read: the worker's writing, red run and brief, plus the gate's suite run. A test copied from its layer's pattern is often 8 to 12 [claude]. The run replaces your guess with its own pace once 2 test beads merge.
7. Write both on one line, as in `Reserve: rank 1, estimate 12 min`, and say in the prose why the cut left it out.

Once the planned beads and the reserve run out with time left, framer.sh
makes more reserve beads from surviving mutants, labelled `reserve` and
`survivor` (testFramer-own.122). Plan none of them yourself. A survivor the
cut can afford still goes in the plan as a gap test or a reserve bead, and
the refill skips any survivor a bead's Driver already names.

Draft one reserve bead per related group of open targets the cut leaves
out, and stop when none are left. A bead with no target isn't drafted. The
reserve counts toward `PLAN_MAX_BEADS` in run.env (20 when unset), which
only stops a runaway graph. When Frank's `edit` reorders the reserve,
renumber the ranks to match.

### Skipped

Every other layer, area or stake the cut leaves out becomes a bead with status
`deferred`. That covers whatever won't fit one bead or needs a capability the
plan lacks. Its description opens with "Skipped." and says what was skipped,
why, and what it would take, like the billing example above. Give it the ID
and labels it would have had, a parent edge, and no other edges. Fold small skips into one bead per area. `PLAN_MAX_BEADS` counts skipped
ones too.

## 6. Write and check `.framer/plan.json`

An edge `{"from_key": A, "to_key": B, "type": "blocks"}` makes A depend on B.
Every bead except the run has a `parent-child` edge to `run`.

```json
{"nodes": [
  {"key": "run", "id": "framer-run", "title": "Run: orders API harness",
   "type": "epic", "priority": 2,
   "description": "<1 to 3 sentences: what the run builds and where the cut falls>",
   "notes": "cut: api, one e2e [frank]\nisolation: shared [frank]"},
  {"key": "entry", "id": "framer-cap-entry", "title": "Capability: harness entry point",
   "labels": ["capability"], "priority": 1,
   "description": "<prose>\n\nProvides: harness/run [layer ...], exit 0 only when all pass\nFiles: harness/run, harness/README.md, harness/.gitignore\nVerify: harness/run --list exits 0"},
  {"key": "e2e", "id": "framer-e2e", "title": "E2E: dictated order path",
   "labels": ["test", "layer:e2e"], "priority": 0,
   "description": "<prose>\n\nDriver: dict-1\nOracle: dict-1, dict-2\nKind: spec\nFiles: harness/e2e/\nProof: <break>"}],
 "edges": [
  {"from_key": "entry", "to_key": "run", "type": "parent-child"},
  {"from_key": "e2e", "to_key": "run", "type": "parent-child"},
  {"from_key": "e2e", "to_key": "entry", "type": "blocks"}]}
```

A reserve node looks like a test node with `"labels": ["reserve", "layer:api"]`
and a `Reserve:` line last in its description.

The run bead's `notes` list each pick as `<key>: <pick>` with its tag from
picks.md, `strategy` included. A draft's notes start with `[claude] draft from Rec values`. Other
node fields are `status` (`deferred` for skips), `notes` and
`acceptance_criteria`.

```bash
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-plan/check-plan.sh" "$ROOT/.framer/plan.json" "$ROOT/.framer/expectations.md"
```

Fix every line it prints and run it again. Go on only when it prints `ok:`.
It reads `gaps.tsv` and the strategy pick beside the plan. Under `gaps` the
ok line adds the targets cited, as in `strategy gaps, 5 of 12 targets cited`.
The ok line totals the line budget, then ends with the first test to start
and the merges before it, as in
`ok: 9 nodes, 3 capability, 4 test, 2 deferred, budget 840 lines. first test framer-e2e after 2 merges: framer-cap-entry, framer-cap-lifecycle`.
With a reserve it adds the count after the tests, as in `4 test, 2 reserve, 1 deferred`.
The check fails past 3 merges, when the first test or a capability on its
chain, past `framer-cap-entry`, lacks priority 0, and when any other bead has
priority 0.

### Warnings for the page

When the cut, a stake or a strategy target lands in Skipped or nowhere, add
a line to the run bead's `notes` that starts `warning: `, one a shortfall.
A cut item kept on a char entry with a plan question isn't a shortfall, so
it gets no warning. Its question and Level show on the go panel instead.
It names what Frank picked that the plan leaves out and why, as in
`warning: Your cut covers less than you asked for: the e2e happy path has no
oracle for android export`. Drop the old warning lines when a replan covers
them. The page's go panel shows each one above the go button, with the
counts, the cut, the reserve and the Skipped list from `plan.json`
(testFramer-own.165). Put the same warnings in your message.

## 7. Create and show

```bash
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bd create --graph "$ROOT/.framer/plan.json"
bd ready --label-any capability,test --plain
bd graph framer-run --compact
bash "$ROOT/.claude/skills/framer-run/framer.sh" reserve
```

`bd create --graph` creates nothing if any ID already exists. If it fails that
way, run `bd show framer-run`. An existing run means an earlier pass made the
plan. `bd ready` must list `framer-cap-entry` and nothing else. Return the
graph, the checker's ok line, the reserve in rank order and each plan question with its Level to framer-run, which shows them to Frank and
waits for his `go` or `edit` before any worker starts.
