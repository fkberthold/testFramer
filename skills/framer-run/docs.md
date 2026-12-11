# Summary docs: RECON.md, BUILD.md and PRESENT.md

These rules hold for all three docs in `.framer/`. Each doc's template, with
its writer, timing and section order, is `.framer/templates/<DOC>.md`.
Frank reads the docs in a browser (`.framer/viewer/`) or in VS Code.

| Doc | Writer | Appears | Then |
|---|---|---|---|
| `RECON.md` | `docs-render.py`, from facts and framer-recon's prose records | when the report goes final, before any pick is shown | rendered whole at each pick, record and merge, so its counts and plan rows follow the run |
| `BUILD.md` | `docs-render.py`, from facts and prose records | after Frank's go, every planned bead as Planned | rendered whole at each merge and read, and again on each prose record the docs agent writes |
| `PRESENT.md` | `docs-render.py`, from facts and prose records | at wrap: `docs-final` renders it whole, then again on each prose record the docs agent writes | rendered again whenever a fact or record changes |

## Docs from data

RECON.md, BUILD.md and PRESENT.md are never edited (testFramer-y7n, frank
2026-12-07). `facts.py` writes every value the docs show to
`.framer/docs/facts.json`, each with its source file. The docs agent writes
each sentence a script can't as a record in `.framer/docs/prose/<DOC>.json`
through `framer.sh prose write`. `docs-render.py` builds the markdown whole
from `layouts/<DOC>.json`, the facts and the records.

- A record types no number. It cites `{key}` and records each value it rested on.
- Naming a SUT file, a test or the CLI needs a fact about it in the record.
- A slot about data needs a claim the facts hold, as `most A of T`.
- A record whose facts changed is stale. One whose claim fails is false. The page marks both, and docs-check fails while either is left.
- `framer.sh prose todo RECON`, `prose todo BUILD` and `prose todo PRESENT` list empty slots, with what each should say, and stale or false records.
- `framer.sh prose review <DOC>` has a second model read each record's numbers back to fact keys, with no values shown, and a script checks them. A record whose words fix a key at a value the fact doesn't hold is disputed until its text changes (testFramer-y7n.8). Once a doc is reviewed, a changed record needs its review again.
- A row note's slot is `<section>/note/<row key>`. A record there replaces the rendered note.
- A hand edit to any of the three is gone at the next render. A record stays.

The report page is a fourth doc, REPORT, built the same way from
`layouts/REPORT.json` (testFramer-1mq.4). `report.py` renders it to one
HTML page, and `framer.sh export DIR [URL]` writes it as the export's
`index.html`. Its 4 slots take records through `framer.sh prose write REPORT`,
checked and reviewed like the others. `prose todo REPORT` lists what's
left, and `report.py check ROOT` must pass before an export goes public.
`rehearsals/demo/report-proof/write-prose.sh` holds run 12's records as a model.

RECON's tables read the recon lanes, `report.md`, `expectations.md`,
`picks.md`, `stakes.md` and, once it exists, `plan.json` with the merges
on main. Run 12's typed RECON.md still said 17 entries, 10 picks and
every plan row Planned at T+82, when the files held 21, 13 and 10 merged.

The rules below hold for what the renderer writes. The checks hold the
renderer and the files it reads to them.

## Content

1. Everything important is in the doc. Other files only confirm it. Each row's last column links the file that backs it.
2. Under the `#` title comes the at-a-glance table, `Status | Item | Fact | Confirm`, 12 rows at most, so it fits one screen. Its notes and one `**Why it matters:**` or `**One line:**` line follow.
3. Keep the template's `##` sections in its order, and each table's columns in its order. A section with nothing to show keeps its heading and says so in one line.
4. Rows are status first. The first cell is one bold word: Done, Passed, Failed, Red, Fixed, Found, Decide, Risk, Pending, Planned, Picked, Stake, In cut, Not cut, Skipped, Dropped, Accepted, Reworked, Open, Answer, Say, Must, Ignore, Default, Unknown, Reserve, Unfinished, Unread or Read.
5. Name a bead by a plain name with its id in parentheses, as `Lock test (component-locks)`. Never write a bead id alone. Mermaid blocks, code and links may hold ids.
6. Every count of failures, errors, skips, deselections or conflicts gives its themes with counts that add up, in the same row, its note or the list after the paragraph: `57 failed: CLI not on PATH 10, missing version tags 47`.
7. Draw graphs and timelines as ```` ```mermaid ```` blocks. Plain-text diagrams don't render.
8. Quote a test's key lines inline in a fenced block, `...` for the gaps, under a link to the file and lines.
9. Give counts, not adjectives. Every number comes from a file you read in this pass. When its input is missing or failed, say `not measured`, never 0. Run 10 said "0 of 23 harness tests are redundant" with no verdict measured. Tag a claim no file backs `[claude]`.
10. End with `## Terms`: one `- **term:** meaning.` item for each id or word a newcomer wouldn't know, such as entry ids (`doc-2`), `bead`, `mutant`. The renderer fills it from `layouts/terms.json` with every term the page uses.

## Row notes

Each table but Sources is followed by a bullet list, one item per row. An
item starts with the row's key cell in bold plus a colon. The key cell is
the first column that isn't Status.

```markdown
| Status | Item | Fact | Confirm |
|---|---|---|---|
| **Passed** | Its own test suite | 1004 passed, 0 failed, 46 fixed | [tests](recon/tests.md) |

- **Its own test suite:** The first round failed 46: missing version tags 46, since migration tests read git tags.
```

A note gives its themes in its own sentence. A nested list under a note
fails the check.

The viewer folds each note under its row and opens it on a click. The
note adds what the row doesn't say: themes, evidence, why it matters. It
never restates the row.

## The suite's row

When the suite is the package's doctests, the `recon.tests.doctests` fact
says so (from the `DOCTESTS:` line in `recon/tests.md`). The suite's row
note states it as a fact, with who runs them, as in "The suite is the
package's doctests, 72 examples in 5 modules. Nothing in the project runs
them." BUILD.md and
PRESENT.md say it once where they give the before numbers
(testFramer-qkr).

RECON.md's glance row for the SUT's own suite is Failed while a `real`
failure is left, and Risk when every failure left is `sut-config`, since
then the SUT's code isn't at fault. With none left it's Passed. The row
links `recon/tests.md`, and "left" means a `FAILED:` line there that no
`deselect` pick covers. Its fact names each open `fail-` pick, as in
`8 passed, 1 failed: CI secret unset 1, pick fail-test_signature open`.
After the picks, a deselected test counts as deselected, with its theme.
A test over the slow-test cap (a `SLOW:` line) counts as deselected from
the fast runs, never passed, and the doc names it with its time. The slow
run (`recon/slow.md`) runs it once in the background. RECON.md says
`slow run pending` until that file shows done, then gives each `RESULT:`
word next to the test's name: passed, failed or fixed, with the fix.
BUILD.md and PRESENT.md give its `WRAP:` result as `passed at wrap` or
`failed at wrap`, or say `not run at wrap`.

## Picks in RECON.md

Every open pick is a Decide row in Frank's answers. Its note names the
pick's key and holds its decision brief from `picks.md`: the question with
its terms explained, the doc's words in quotes and the code lines with
paths, the intent and its confidence, each option's assertions with what a
user sees and the risk, the rec and why, and what happens if unanswered.
The renderer copies each part of the block as one short paragraph,
indented under the note, so the brief's words are framer-recon's, written
once in `picks.md`. Frank reads the note while he answers, so it carries
the whole brief. When the code at a brief's `Code:` path:line no longer
reads as quoted, the note says the brief is stale.

```markdown
- **Two device types at once:** Pick intent-doc-4. Can a user pick `-a` (Android) and `-i` (iOS) together?

  The error message says no: "You must define only one device type." (`__main__.py:313`). The code lets it through, since the check fires only when all four flags are set.

  Intent is high: the message and the README agree. With doc, tests assert `-a -i` exits with that error and fail today. With code, they assert it runs, which locks the bug in. Recommend doc. If unanswered, no test asserts either side.
```

## What the stakeholder means

RECON.md's `What does the stakeholder mean?` section has one row per
behavior in each risk area. It states what the stakeholder meant from
sources other than the code: docs, help text, error messages, commits,
the changelog, existing tests and their names, and issues. Its Confidence
cell is high, medium, low or none. Its Kind cell is spec,
characterization or intent pick. Intent found at high or medium makes it
spec. Low or none makes it characterization on a low-risk path and an
intent pick on a high-risk one. The renderer reads it from the files: an
entry with an `intent-<id>` block in `picks.md` is an intent pick, else
its confidence decides. The Status is Found for spec, Unknown for
characterization, and Decide, Picked or Default for an intent pick, by its
pick's state. The Confirm cell links the source, and the note quotes each source's words with its
citation. The section's first sentence counts spec, characterization and
intent picks apart.

## From history

RECON.md's `From history` section has one row per entry the history lane
wrote (testFramer-6w8.12): a past fix's behavior, or an open bug report's.
Its first sentence counts the fix commits in `recon/history.tsv`, those
with no test, those that name an issue, and the entries. The Status is Risk
for a fix that came with no test, Tested once a test holds the code to it,
and Open for an open report. The Confirm cell links the issue, or the
fix's diff under `logs/history/`. PRESENT.md's `What the harness added`
table adds a row for past bug fixes with a test, before and after, and one
for open reports a test pins.

## Reserve

BUILD.md and PRESENT.md each have a Reserve section, one row per reserve
bead, from `framer.sh reserve` and the `.framer/reserve.tsv` it writes.
With no reserve beads, the section says so in one line.

- BUILD.md opens the section with the estimate rule, the first line `framer.sh reserve` prints. A row's Fact says in reserve, pulled, merged or started, not finished. Status is Reserve, Pending, Done or Unfinished.
- BUILD.md quotes every line of `.framer/reserve.log`, each as `pulled in <title> at T+<n>, estimate <m> min, <k> left`, in a `text` block after the table.
- PRESENT.md's Fact says merged, started, not finished, or left in reserve.
- A bead still in reserve gives its reason from `reserve.tsv` in the row or its note, such as `at T+50 it needed 15 + 5 gate + 3 buffer = 23 min, 20 left before the build's stop`.
- `reserve.log` also holds `from survivor <id>: <behavior>` lines, one per survivor bead dispatch made. BUILD.md quotes them with the pulls.
- PRESENT.md's Reserve section gives the count line `framer.sh survivors` prints, then a Survivors table with one row per row of `.framer/survivors.tsv`. Status is Done for a test whose mutant died or a survivor another test killed, Reworked for one that survived the kill check, Pending for a test not merged, Accepted for wording-only or likely equivalent, and Open for one left. The Fact gives the reason.
- PRESENT.md's mutation row gives gain.md's whole-SUT score over every meaningful mutant, as a range when some aren't known yet, then a second row for the rate where the harness runs, so labelled. Never give the reached-code rate alone or as the headline: in the run 12 roll-forward it read 58.6% while the whole score was 23.5% to 28.7% (testFramer-a8z). When gain.md says FAILED, the row's Status is **Failed**, it gives no after score, and it names the cause gain.md gives (.161).

## Value audit

PRESENT.md flags every harness test that only pins wording. `survivors.py audit` writes `.framer/value-audit.tsv` at wrap, and each `pins-wording` row there gets a Risk row in Gaps and skips. Its Gap names the test, its Fact says `pins wording`, and its note gives the row's why. With none flagged, the section says `0 tests pin wording` in its first sentence. A test is documentation, so one that breaks on a harmless rewording misleads its reader (testFramer-own.139).

## Read queue and gate reads

A test or capability whose checks all pass merges on its own and joins the
read queue (testFramer-own.120, .170). `.framer/gate-log.md` holds every
gate event, and `gate-log.sh queue` prints the queue.

- BUILD.md's Read queue section has one row per auto merge. Capabilities come first, then tests, each in merge order. Status is Unread until Frank says `read <id>` or `rework <id> <why>`, then Read.
- A capability's Item starts `Capability:`. Its Proves is the first sentence of `.framer/explain/<id>.md`, or `Summary pending [claude]` until `ask.py explain` writes it. Its note gives the whole summary.
- A test row's Proves is the brief's Proves line. It links the brief and `gate-log.md`. Its note gives the brief's Break and Guesses.
- The section's first sentence counts the auto merges and how many Frank read, and names `read <id>` and `rework <id> <why>`.
- PRESENT.md's Gate reads section says `<n> merged on their checks alone, <n> read by Frank before merging, <n> of <n> read since`, from `gate-log.sh counts`.

## Defaults

The coverage method, test cleanup and the property tool are defaults, not
picks. Each is a Default row in RECON.md's Frank's answers, with its
choice and one line of reason. Its note says Frank can change it by
saying so. A default Frank changed becomes Picked.

The strategy is a Default row too when the suite is none, thin or unknown
(testFramer-own.147). Its choice is `risk`, and its reason gives the class
and the line and risk figures from the `MATURITY:` line. Its note says
Frank can say `strategy gaps`. An unknown class keeps its NOTE. A mature
suite's strategy is a Decide row with its full brief, like any open pick.

## Links

Paths are relative to `.framer/`: `recon/shape.md`, `../harness/run#L12`,
`../sut/app/orders.py#L5-L9`. A line anchor must be inside the file. A
section anchor is the heading in lowercase, punctuation dropped, spaces as
hyphens: `BUILD.md#coverage-gain`. Link a file, never a directory.

## Explore links

A table row that names a SUT file, a harness test or a stake links it into
the viewer's Explore tab, so Frank can open what the row is about in one
click. The link target is `viewer/index.html#explore/<view>/<id>`:

| A row names | In the row as | Link to |
|---|---|---|
| a SUT source file | `` `orders.py` `` or `` `sut/app/orders.py` `` | `viewer/index.html#explore/file/orders.py` |
| a harness test | `` `test_cap_refuses_six` `` | `viewer/index.html#explore/test/test_cap_refuses_six` |
| one of Frank's stakes | stake 2 | `viewer/index.html#explore/stake/stake-2` |
| a ranked risk area | area 1 | `viewer/index.html#explore/stake/area-1` |

Put the link on the name itself, as
``[`orders.py`](viewer/index.html#explore/file/orders.py)``. A file view link
may add `/after/L<n>` for a line. A basename two files share takes its path
from the root. Other views are `#explore/map`, `#explore/map/gain`,
`#explore/group/<group>` for one package or directory, `#explore/tests` and
`#explore/stakes`. The Explore tree comes from `explore.py` at recon final,
after each merge and at wrap, and a view the run hasn't measured yet says so.

## Writing

Write for a reader who has never seen the project or the rig, as in the
shared export (testFramer-1mq.12). That reader must never feel lost.

- No em dashes and no semicolons. Sentences of 25 words or fewer, active voice.
- The first sentence of a section states its conclusion.
- Use the short common word: "the project", not "the SUT", and "minute 12 of the build", not "T+12".
- Say what a thing means, not the rig's name for it. "The most bug-fixed file (43 bug fixes in 117 changes)", not "hotspot rank 1, churn 117".
- A rig word you can't avoid (bead, stake, pick, mutant, risk area) gets a short clause on first use, as "a stake, a behavior Frank said matters most".
- Never write a rig-internal token: a lane's LINE or RISK line, CHECK_STOP, BUILD_START, "rec", "go" as a noun, "merged auto", "read live", "blast radius".
- Say why a reader should care: what breaks, and who would notice.
- Name each count as `canon.py` does, with its fact key: `trace.tests` tests, `harness.runs` test runs, `gain.mutants.scored` scored mutants, `beads.total` beads in all. Two numbers under one name lose the reader, as 1607, 1620 and 3074 did in the quantstats export (testFramer-1mq.14). The check fails on a canonical count that disagrees with its fact.
- Say "the user" for the person who directed the run. The pages show the `[frank]` tag as [user].

Run 12's RECON row read "The stakes lane says: ... Hotspot rank 1: 43 fix
commits, churn 117." Frank, who runs the rig, couldn't tell what it meant.
The same row now reads "Top risk area: metric math, in `stats.py`, the
most bug-fixed file (43 bug fixes in 117 changes). What goes wrong: wrong
Sharpe or drawdown."

`layouts/terms.json` is the glossary. Each page's Terms list takes every
term the page uses from it. `layouts/jargon.json` lists the rig words a
newcomer can't follow. The check fails on one used with no definition on
the page, and on a rig-internal token anywhere. Add a word to the glossary
before you use it, or say it in plain words.

## Check

Run the check after every write, and fix what it prints until it prints
nothing:

```bash docs-check
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-run/framer.sh" docs-check RECON
```

Pass `BUILD` or `PRESENT` in place of `RECON` for the others. It checks
every link, bare bead ids, themes on counts, a note on every row and no
nested list in one, section and column order, the status words, the Terms
section, rig jargon left with no definition on the page (`layouts/jargon.json`),
the gain, branch and maturity numbers against `gain.md` and
`recon/coverage.md`, a redundancy count or mutation after score with no data behind it, a link to `../harness/TRACE.md` once it exists, the suite's row against `recon/tests.md` and
`picks.md`, a name for each slow test with its slow run result, an
Explore link on each row that names a SUT file, harness test or stake, a
view and target that exist for each Explore link, the
Reserve section against `reserve.log` and `reserve.tsv`, and the Read queue
and Gate reads against `gate-log.md`. For
RECON it also checks every open pick's brief in `picks.md`, a note in
Frank's answers for each, two options or more on every pick and DECIDE
line, and the stakeholder section's confidence, kind and source cells.
