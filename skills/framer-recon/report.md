# Report and picks rules

`.framer/report.md` is the one screen Frank reads to make his picks in sixty
seconds. A report that needs scrolling is written for its writer. Rewrite it
whole from the lane files each time a lane finishes, so a partial report is
always readable.

## Fit

The report is 24 lines or fewer, each 100 characters or fewer, in plain ASCII.
Run this after every rewrite. It prints nothing when the report fits.

```bash
awk 'length > 100 { print "line " NR ": " length " chars" } END { if (NR > 24) print NR " lines" }' "$ROOT/.framer/report.md"
```

Cut detail until it prints nothing. Evidence lives in the lane files, so the
report only points at it.

## Shape

```
STATUS: partial 5/10 lanes 14:07
STAND UP:     ...
SUT SHAPE:    ...
LAYERS LIVE:  ...
EXISTING:     ...
COVERAGE:     ...
STAKES:       ...
HOLES:        ...
CUT LINE:     ...
DECIDE:       cut  e2e+3api | e2e+5api   (rec e2e+3api)
```

Values start at column 15. Keep this order. Line 1 takes one of three forms,
where `<n>` counts lanes that show done or failed:

- `STATUS: partial <n>/10 lanes <HH:MM>` while lanes run
- `STATUS: final 10/10 lanes <HH:MM>` once all have ended
- `STATUS: final <n>/10 lanes <HH:MM>, unfinished: <lane>, <lane>` at the LATE deadline

## Fields

| Field | From | Write |
|---|---|---|
| STAND UP | standup | `yes, via <command> (<n>s)`, or `no, <what blocked>` |
| SUT SHAPE | shape, map | the shape, then languages, parts, stores and externals |
| LAYERS LIVE | surface, standup, the tools lane's TOOLS line | `<layer> yes (<tool>)` or `<layer> no (<why>)`, for e2e, api, component, unit |
| EXISTING | tests | test files, tools, layers covered, the run result after fixes, then `<n> fixed by <how>` |
| COVERAGE | coverage, mutation | `<n>% line via <how>`, `trial <n>% line via <how>` when the SUT has none configured, or `not configured`. Then the risk modules' figure and the maturity class, then the mutation run (below) |
| STAKES | stakes.md, stakes | Frank's lines first, tagged `[frank]`, then the top area tagged `[claude]`. With none from him, `none from Frank yet`, untagged |
| HOLES | coverage, mutation, surface, stakes, docs, history | high-stakes areas with the least coverage or the most survivors, then the conflicts by name (see Conflicts) |
| CUT LINE | every lane, run.env | see CUT LINE below |

- A field still waiting says `pending (<lane> running)`.
- A field whose lane failed says `unknown, <lane> failed: <reason>`.
- A live layer with no tool yet says `yes (<tool> default)`, from the DEFAULT line for its tool.
- A failed stand-up makes e2e and api `no (stand-up failed)`.
- `Holes:` lines in lane evidence feed HOLES.
- Copy the coverage lane's `trial` label. A trial isn't configured coverage.
- The coverage lane's `SUBPROCESS:` line adds a fact to COVERAGE, as in
  `trial 74% line via pytest-cov, CLI subprocesses included`. A blind
  spot reads `CLI subprocesses not measured`.
- Each `SLOW:` line in `recon/tests.md` adds to EXISTING, as in
  `1 slow, slow run pending (test_build 172s, cap 60s)`. A slow test is no
  pick and no failure count in the fast runs.
- The slow run isn't a lane. Once `recon/slow.md` shows done, each
  `RESULT:` word replaces `slow run pending`, as in
  `1 slow fixed by devbox add zlib, then passed (172s)`. COVERAGE adds
  the lines its merge gained, as in `+40 lines from the slow run`. A
  `failed` result adds a NOTE line with its class and cause. It gets no
  pick, since the picks may be answered by then.
- The maturity class comes from the coverage lane's `MATURITY:` line:
  `none`, `thin` or `mature`, after the risk modules' figure, as in
  `61% line via .coveragerc, risk 12%: thin`. The numbers behind it stay
  on that line in `recon/coverage.md`.
- `unknown` on that line means the coverage run was degraded, so no class
  was drawn. Write `unknown, degraded run` and its reason, as in
  `risk 97%: unknown, degraded run 640 of 1004 tests ran`, and add a NOTE
  line. Never write a class the line doesn't give. Its strategy is still
  a default, `risk`, with the NOTE beside it.
- HOLES names the top risk-module file in `recon/hotspots.tsv` with its
  fix count, as in `worker.py 8 fixes`, when it has one and fits.
- The mutation run isn't a lane. COVERAGE ends with `mutation pending`
  until `recon/mutation.md` shows done, then with its score both ways, as
  in `mutation 224/244 killed, meaningful 80/96`, or `mutation skipped`
  with the reason. Take both from the MUTATION line. The meaningful score
  leaves out None replacements, which any crash kills. Its survivors are
  holes: name the module with the most, as in `retry.py 6 survivors`, and
  how many are behavior, from `gain/survivors-before.tsv`, as in
  `4 behavior`. Count `survived` rows only. A `no-tests` mutant sits on a
  line no test runs, which the coverage figure already shows.
- The history lane's LINE adds to EXISTING the past fixes that came
  with no test, when it fits, as in `4 of 6 past fixes had no test`.
  Its `Holes:` lines name open bug reports, and HOLES names the top one,
  as in `open bug #20 refund`.
- EXISTING counts come from the tests lane's final full run. A failure there is
  `real` or `sut-config`. Name each class with its count, as in
  `2 fail (real: retry race)`. Never write "environment" or "needs a
  service" as a cause. The tests lane fixes those and reruns.
- Each failure left is a `fail-<test>` pick (see picks.md below), so
  EXISTING needs no word on what to do with it.

Layer names are e2e, api, component and unit everywhere. For a library or a
CLI, e2e names the top of its pyramid from the shape table in `SKILL.md`, as
in `e2e yes (property over public API)`.

Reread `stakes.md` on every rewrite. If it changes after the report is final,
because Frank typed stakes during the pause, rewrite STAKES, HOLES and CUT LINE
and keep line 1.

## Conflicts

A `Conflict:` line is a doc and code disagreement. Frank settles it before a
test encodes either side, so the report names it. Once the docs lane shows
done, list the conflicts on every rewrite. Entries a later `Supersedes:`
replaces are left out.

```bash
awk 'function keep() { if (c != "") { n++; ids[n] = id; out[n] = id " | " l " | " cl " | " c } }
  /^### / { keep(); id = $2; l = "-"; cl = ""; c = "" }
  /^Layer:/ { l = $2 }
  /^Claim:/ { cl = substr($0, 8, 70) }
  /^Conflict:/ { c = (c == "" ? "" : c " / ") substr($0, 11, 90) }
  /^Supersedes:/ { s = substr($0, 13); gsub(/,/, " ", s); m = split(s, a, " "); for (i = 1; i <= m; i++) sup[a[i]] = 1 }
  END { keep(); for (i = 1; i <= n; i++) if (!(ids[i] in sup)) print out[i] }' "$ROOT/.framer/expectations.md"
```

It prints `<id> | <layer> | <claim> | <what the code does>`. Rank the lines.

1. A conflict on a path the plan would test comes first. Its layer is in the
   cut (the `cut` pick, else its rec), and its claim names a route or module
   in STAKES or HOLES.
2. Within each group, order by stakes: Frank's lines, then the stakes lane's
   order of areas.
3. Conflicts with one cause take one place, under the entry of higher rank
   (doc before inv). One cause means the same code line, or a Conflict line
   that says it inherits another's. The place's Evidence names the others.

HOLES names the top conflicts in rank order, as `<id> <2 to 4 words>`, as
many as fit and at least one. It ends with `+<n> more` for the rest. Each of
the top 3 that sits on a tested path gets an `intent-<id>` picks block,
such as `intent-doc-10`. The others stay in `expectations.md` and only the
`+<n>` counts them. Once an intent block exists, keep it.

## Intent picks

An intent pick asks what the code should do, so tests assert what the
stakeholder meant and not what the code happens to do. Testing code as
written locks its bugs in. Two cases raise one:

- one of the top 3 conflicts on a tested path (above)
- an unknown on a high-risk path (see Stakeholder intent)

The docs lane drafts a brief for each conflict and unknown under
`## Briefs` in `recon/docs.md`. Copy the brief into the block, fix what
the later lanes changed, and set Rec. Every part of the brief is required,
and `framer.sh docs-check RECON` names a missing one. A conflict from a
real SUT, written out. Its message line is real. The other line numbers
and the run's output are illustrative.

```
## intent-doc-4
Kind: intent
Q: Can a user pick two device types at once? You choose a source with -a (Android), -i (iOS), -e (exported chat) or --import (JSON).
Terms: A flag is an option typed after the command, like -a. `args.android` is True when -a was typed. In Python, `and` is true only when both sides are.
Doc: "You must define only one device type." (sut/__main__.py:313)
Code: `if args.android and args.ios and args.exported and args.import_json:` (sut/__main__.py:312) fires only when all four are set, so -a -i runs.
Intent: high. The error message states it, and the README describes each mode alone (sut/README.md:40).
Options: doc, code, ask
If doc: tests assert -a -i exits with that error. A user sees the error. Risk: the tests fail today, which exposes a real bug.
If code: tests assert -a -i runs. A user sees the Android export start, with no error. Risk: it locks the bug in.
If ask: no test asserts either side. A user sees no change. Risk: the mode check goes untested until Frank asks.
Evidence: ran `wtsexporter -a -i -d msgstore.db` on an empty scratch file: it went on to read the file, with no device-type error (.framer/logs/docs/doc-4.log). sut/__main__.py:313 against sut/__main__.py:312 (expectations doc-4)
Rec: doc [claude]
Why: The message and the README agree, and only the condition disagrees. A check that needs all four flags looks like a typo for "two or more".
Unanswered: it stays open, and no test asserts either side.
Pick:
```

- Terms explains every flag, idiom and language term the question or
  the code line uses, for a reader who doesn't know the language.
- Doc quotes the doc's exact words with a path and line. An unknown has
  no written claim, so Doc says `none found` and what was searched.
- Code quotes the deciding lines, short, with a path and line.
- Intent rates the evidence of what was meant `high`, `medium` or
  `low`, then cites it. A commit that changed one side on purpose
  counts, and so does a test, a help text or an issue.
- Each option gets one `If` line. Each says what tests would assert,
  what a user sees and the risk. `If current:` and `If code:` say what the
  code does today, so Evidence quotes one run, as `Evidence: ran
  \`<command>\`: "<output>" (<log>)`, or the If line ends `[claude]
  unverified`.
- Why gives the rec's reasoning in 2 or 3 sentences.
- Unanswered says what happens if Frank doesn't answer.

A conflict offers `doc`, `code` and `ask`. `doc` means tests hold the
Claim. `code` means tests hold what the code does. An unknown offers
`current`, a word for the other reading, and `ask`. `current` means tests
hold what the code does now, as Frank's stated intent. `ask` means Frank
asks the people watching, and no test pins the behavior until he answers.
The rec comes from the intent evidence, such as a commit that changed one
side on purpose.

## Stakeholder intent

RECON.md's `What does the stakeholder mean?` section says, per risk area,
what the stakeholder meant, from sources other than the code. The docs
lane gathers them as entries with an `Area:` and a `Confidence:` line,
and recon/docs.md lists them. Class each behavior in a risk area by its
best entry:

| Intent | Risk | Kind | Means |
|---|---|---|---|
| found, `high` or `medium` | any | spec | a `doc` or `inv` entry backs the test, and its Oracle cites it |
| unknown, `low` or `none` | low | characterization | a `char` entry backs it, counted apart from spec |
| unknown, `low` or `none` | high | intent pick | an `intent-<id>` block, at most 2 of these |

A path is high risk when it's in the stakes lane's `RISK:` line, a top-3
area of `recon/stakes.md`, or one of Frank's stakes. A conflict is an
intent pick whatever its confidence, as Conflicts says.

## CUT LINE

The cut comes from this run's evidence. The rig presets none, and the
example's numbers are never a basis. Work it out in this order.

1. Minutes left: `CHECK_STOP` minus T. Before `BUILD_START`, T is 0.
2. Take off the stand-up time still needed, if the SUT isn't up.
3. Count the capabilities the live layers need. For a service they're
   lifecycle, API client, auth, seed and cleanup. A library needs generators
   for its public types. A CLI needs a build-and-invoke helper and input
   files. Use the surface and standup evidence.
4. Place layers top down, e2e first, against the `run.env` checkpoints
   `CHECK_FIXTURES`, `CHECK_E2E` and `CHECK_API`.
5. Keep the plan under PLAN_MAX_BEADS from run.env (20 when unset), skipped ones included. It only stops a runaway.
6. Spend the counts on STAKES first, then HOLES.

Write what lands by CHECK_STOP, then what comes if the run is ahead, as in
`e2e happy path + <n> api by T+<CHECK_STOP>. component on <area> if ahead [claude]`.
Put the numbers you used on the `cut` block's Evidence line, so Frank can
correct the basis in one word. Each `If` line of the cut block names what that option lands, in the
order the plan builds it, so Frank sees what each choice buys.

## DECIDE lines

Each open picks block gets one line:
`DECIDE:       <key>  <option> | <option>   (rec <option>)`.

- Order them standup, cut, strategy, intent-<id> in rank order,
  fail-<test>, others.
- Drop a key once its `Pick:` is filled.
- The rec is one of the options, spelled the same, so "ok" maps to a word.
- To fit 100 characters, drop options past the second, keeping the rec.
  Never shorten one. A DECIDE line offers two options or more.
- Past 24 lines, end with `DECIDE:       +<n> more in .framer/picks.md`.

## DEFAULT lines

Mechanics get a default, never a pick: the coverage method, test cleanup,
isolation, the tool for each layer and the property tool. A pick is only
for intent or stakes. A stakes question whose answer the evidence already
gives is a default too, such as the strategy on a suite that isn't mature
(testFramer-own.147). Each default
gets one line after the DECIDE lines, with its reason in a few words:
`DEFAULT:      <key>  <choice>   (<reason>)`, as in
`DEFAULT:      cleanup  tmp-per-test   (tests write files, no store)`.
Frank changes one by saying so, and framer-run records it with
`framer.sh pick`. Past 24 lines, drop DEFAULT lines before DECIDE lines,
since picks.md holds them.

## NOTE lines

A lane `Finding:` that only Frank can act on gets one line after the DECIDE
lines: `NOTE:         <finding> (<lane file>) [claude]`. An unusual name on a
declared dependency is one. A NOTE is no picks block and holds up no lane,
since the SUT's declared dependencies are installed as declared.

## picks.md

Determinations live only in `.framer/picks.md`, in the block format its
header shows. A default is a block whose `Pick:` you fill as
`Pick: <rec> [default]`, so `framer.sh picks` never lists it and every
reader finds its value. For each lane DECIDE or DEFAULT line:

- No block for the key: append one. Copy Options and Rec, tag Rec `[claude]`,
  and put the evidence pointer on the Evidence line. Write the rest of the
  brief (see Intent picks). For a default, add `Why: <the reason>` and fill
  `Pick:`.
- A block whose `Pick:` is empty: update Options, Evidence and Rec in place.
- A block whose `Pick:` ends `[default]`: update it in place, Pick too.
- A block whose `Pick:` is filled by Frank: leave it. If new evidence
  contradicts the pick, add `Since: <fact> (<pointer>) [claude]` under it and tell Frank.
- A line that asks what another block asks: add its evidence to that block.
  `tool-property` is `tool-e2e` when e2e is the property test, and that
  block is a default too. A disagreement an `intent-<id>` block covers
  needs no block of its own.
  A line about a secret or setting that a `FAILED:` test needs, such as
  the stand-up's `secret` line, belongs to that test's `fail-` block.

Each `FAILED:` line in `recon/tests.md` gets a `fail-<test>` block. The
key is `fail-` plus the test's name, the part of its id after the last
`::` or `/`, with brackets cut. The block copies the line's options and rec,
and its `Test: <test id>` line holds the full id, which `framer.sh pick`
reads.

```
## fail-test_signature
Q: test_signature fails: CI sets TALLY_SERVICE_KEY from a secret. Deselect it, keep it as a known failure, or fix it?
Options: deselect, keep
Test: tests/test_sign.py::test_signature
Evidence: sut-config, ci.yml:18 passes the secret, sign.py:12 raises without it (recon/tests.md)
Rec: deselect [claude]
Pick:
```

`deselect` drops the test from every later suite run. `framer.sh pick`
lists its id in `.framer/deselect.txt`, and `sut-env.sh` hands that to the
tests and coverage lanes and the mutation run. `keep` leaves it as a known
failure, named in RECON.md. `fix` reruns the tests lane on that one test
(see framer-run). A block for a test that no longer fails stays, with a
`Since:` line.

The coverage lane's `strategy` line comes on every run with a coverage
result. `risk` plans as the cut says, steered by coverage gaps. `gaps` makes
survivors and uncovered risk lines test beads ahead of general tests. Gap
tests need a suite whose gaps are few enough to name, so the class decides
whether to ask (testFramer-own.147):

- A none, thin or unknown suite gets `DEFAULT: strategy: risk (<class and
  numbers>)`. Its block fills `Pick: risk [default]`, and its `Why:` is the
  class and its numbers, as in `thin, 412 tests ran, 30.8% line, risk
  modules 12.0%, mature at 80/70`. The unknown class keeps its NOTE line.
  Frank overrides it with `strategy gaps`.
- A mature suite gets `DECIDE: strategy: risk, gaps (rec gaps)`. Its block
  asks `Q: Plan top-down from risk, or from the gaps the suite leaves in
  the risk modules?`, and its Evidence is the `MATURITY:` line. It's a
  stakes pick with the full brief. Terms explains the maturity class and
  the thresholds in plain words. `If risk:` and `If gaps:` each name what
  the plan builds first and what waits. Why weighs the trade-off: gaps
  fills the holes a good suite leaves, and risk proves the top layer
  first.

Raise these keys yourself when the evidence makes them live, even with no lane
DECIDE line:

| Key | Live when | Q |
|---|---|---|
| standup | stand-up failed, or there are two ways up | How do we stand the SUT up, or do we drop the live layers? |
| cut | always | Which layers, and how far? |
| strategy | the coverage lane's `DECIDE: strategy:` line, a mature suite | Plan top-down from risk, or from the gaps the suite leaves in the risk modules? |
| intent-<id> | a top-3 conflict on a tested path, or an unknown on a high-risk path (see Intent picks) | <what the code should do, in plain words>? |
| fail-<test> | a `FAILED:` line in `recon/tests.md` | <test> fails: <cause>. Deselect it, keep it as a known failure, or fix it? |

standup, cut and strategy are stakes picks. intent-<id> is an intent
pick. Each block carries its `Kind:` line.

Raise these as defaults, with `Pick: <rec> [default]` and a `Why:` line:

| Key | Live when | Default |
|---|---|---|
| coverage | the coverage lane's `DEFAULT: coverage:` line | its method, subprocesses included when the SUT's tests start one |
| strategy | the coverage lane's `DEFAULT: strategy:` line, a none, thin or unknown suite | `risk`, with the class and its numbers on `Why:` |
| cleanup | tests will leave data that persists | `tmp-per-test` for files. For stored data, the cheapest way the evidence shows, such as unique names per test |
| tool-property | the tools lane's `tool-property` line, or `tool-e2e` when e2e is the property test | the rec, from the profile's Property candidate |
| tool-<layer> | a live layer has no existing tool | the tools lane's rec for that layer |
| isolation | tests will hit a running SUT that keeps state, even one process with a database file | `shared`, or `per-worktree` when tests change state another test reads |
| home-<layer>, home-support | the tests lane's `DEFAULT: home-` lines, one per Map line of `.framer/conventions.md` | the SUT's own directory for that layer's tests, or for shared helpers. A filled pick overrides the Map line |

Add a key for any other branch the evidence shows. Options and Rec come from
this run's evidence, except that an intent block always offers `ask`, plus
`doc` and `code` for a conflict. Each option is one token without spaces, such as
`e2e+3api` or `per-worktree`. The SUT's existing tool for a layer wins, so that
layer gets no `tool-` block.

## Example

The numbers are invented. A service with a UI, final:

```
STATUS: final 10/10 lanes 14:12
STAND UP:     yes, via `scripts/dev/up.sh` then `python -m notes` (48s)
SUT SHAPE:    service with UI: Python API, server pages, Redis, 1 external (mail)
LAYERS LIVE:  e2e yes (playwright default) / api yes (pytest) / component yes (pytest) / unit yes (pytest)
EXISTING:     12 files, pytest, all unit. 40 pass, 2 fail (real: tz parse), 9s. 3 fixed by PGHOST
COVERAGE:     61% line via .coveragerc, risk 12%: thin. mutation pending
STAKES:       [frank] a lost note is the worst case. Then auth, 0 tests (recon/stakes.md)
HOLES:        auth 0%, note delete 12%. conflicts: doc-4 page size 100 vs 50, +1 more
CUT LINE:     e2e happy path + 3 api by T+75. component on delete if ahead [claude]
DECIDE:       cut  e2e+3api | e2e+5api   (rec e2e+3api)
DECIDE:       intent-doc-4  doc | code | ask   (rec ask)
DECIDE:       intent-char-2  current | utc | ask   (rec ask)
DEFAULT:      strategy  risk   (thin, 61% line, risk modules 12%)
DEFAULT:      isolation  shared   (one process, tests make their own notes)
DEFAULT:      cleanup  delete-api   (API deletes what each test made)
```

A library and a CLI change two lines each:

```
SUT SHAPE:    library: Python date parsing, pure functions, no I/O
LAYERS LIVE:  e2e yes (property over public API, hypothesis default) / api no / component no / unit yes
SUT SHAPE:    CLI: Go binary, 9 subcommands, reads and writes local files
LAYERS LIVE:  e2e yes (invocations, bats default) / api no / component yes / unit yes (go test)
```
