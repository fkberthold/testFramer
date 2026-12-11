<!--
RECON.md template. The rules for all three docs are in
.claude/skills/framer-run/docs.md. Read them first.

Writer: docs-render.py renders .framer/RECON.md whole from
skills/framer-run/layouts/RECON.json, facts.json and framer-recon's prose
records, when the report goes final and again at each pick, record and
merge (testFramer-y7n.5). Nobody edits it. This file gives the section
order and the columns docs-check holds the render to.

Sources: report.md, recon/*.md, recon/mutation.md, recon/slow.md, recon/history.tsv, picks.md,
expectations.md, stakes.md, plan.json. The stakeholder section comes from
the entries' Area and Confidence lines and recon/docs.md. Every number comes from one of them.

Keep every ## section in this order, and each table's columns as they are.
Drop this comment. Replace each <angle> placeholder. A section with nothing
to show keeps its heading and says so in one line, with no table.
-->
# Recon: <SUT name>

| Status | Item | Fact | Confirm |
|---|---|---|---|
| **<Status>** | <Item> | <one fact with counts> | [<file>](<path>) |

- **<Item>:** <What the row doesn't say: themes with counts, evidence, why it matters.>

**Why it matters:** <one or two sentences on what recon means for the plan.>

## User's answers

<One sentence: how many picks, how many answered, how many took the recommendation, and how many defaults recon applied.>

| Status | Question | Options | Recommended and picked | Based on | Confirm |
|---|---|---|---|---|---|
| **<Status>** | <pick in plain words> | <options> | <rec, then Frank's pick> | <the evidence in a few words> | [<file>](<path>) |

- **<pick in plain words>:** <Pick <key>. For an open pick, its decision brief from picks.md: the question with its terms explained, the doc's words in quotes and the code lines with paths, the intent and its confidence, what each option's tests assert and what a user sees, the rec and why, and what happens if unanswered. For an answered pick or a default, what it decided and what changes if Frank picks otherwise.>

## Shape

<One sentence: the shape, and what the top of the pyramid is for it.>

| Status | Item | Fact | Confirm |
|---|---|---|---|
| **<Status>** | <Item> | <fact> | [<file>](<path>) |

- **<Item>:** <note>

## Stand-up

<One sentence: up or not, how long, with how many commands.>

```sh
<the commands that stood it up, as run>
```

| Status | Item | Fact | Confirm |
|---|---|---|---|
| **<Status>** | <Item> | <fact> | [<file>](<path>) |

- **<Item>:** <note>

## Existing tests and coverage

<One sentence: passed, failed and errored counts, with the themes of any failure.>

| Status | Layer | Fact | Confirm |
|---|---|---|---|
| **<Status>** | <layer> | <counts, with themes for any failure or skip> | [<file>](<path>) |

- **<layer>:** <note>

**Holes:** <what no test asserts, from the report's HOLES line.>

## Maturity and mutation

<One sentence: the maturity class and the mutation state, as the COVERAGE line has them.>

| Status | Measure | Fact | Confirm |
|---|---|---|---|
| **<Status>** | Maturity class | <class: none, thin, mature or unknown, with the line and risk figures> | [coverage](recon/coverage.md) |
| **<Status>** | Risk modules | <covered of statements per risk module> | [stakes](recon/stakes.md) |
| **<Status>** | Mutation | <pending, or killed of sampled, survivors by theme> | [mutation](recon/mutation.md) |

- **Maturity class:** <What the class means for the strategy, a default unless the suite is mature, and the thresholds.>
- **Risk modules:** <Which modules and why they rank as risk.>
- **Mutation:** <Tool, sample size, survivors by theme with counts, or when it will land.>

## Doc and code conflicts

<One sentence: how many conflicts among how many entries, with themes and counts.>

| Status | Entry | The doc says | The code does | Confirm |
|---|---|---|---|---|
| **<Status>** | <plain name> (<entry id>) | <doc claim> | <code behavior> | [expectations.md:<line>](expectations.md#L<line>) |

- **<plain name> (<entry id>):** <Doc and code locations, and which side the tests hold.>

## Stakes and risk areas

<One sentence: Frank's stakes, and which risk ranks they match.>

| Status | Rank | Area | What goes wrong | Confirm |
|---|---|---|---|---|
| **<Status>** | <n> | <area> | <how it breaks> | [stakes](recon/stakes.md) |

- **<n>:** <Why it ranks here, and whether the plan covers it.>

## What does the stakeholder mean?

<One sentence: how many behaviors across how many risk areas, split as spec, characterization and intent picks.>

| Status | Area | Intended behavior | Confidence | Kind | Confirm |
|---|---|---|---|---|---|
| **<Status>** | <risk area> | <the behavior the stakeholder meant, with its entry id> | <high, medium, low or none> | <spec, characterization or intent pick> | [<source>](<path>) |

- **<risk area>:** <Each source's words with its citation: a doc, help text, an error message, a commit, the changelog, a test or its name, an issue. Why the confidence is what it is. For characterization, what was searched and found nothing.>

## From history

<One sentence: how many fix commits, how many came with no test or name an issue, and how many became behaviors to test or open bugs to pin.>

| Status | Fix | Behavior | Test with the fix | Confirm |
|---|---|---|---|---|
| **<Status>** | <the fix commit, or the open issue> | <the behavior the fix restored or the report expects, with its entry id> | <the test that came with the fix, or none> | [<issue or diff>](<link>) |

- **<the fix commit, or the open issue>:** <The issue's words, why the confidence is what it is, and the merged tests that hold the code to it.>

## Draft plan

<One sentence: how many work items, by kind. Before the plan exists: the plan is drafted after recon.>

```mermaid
flowchart LR
  %% Arrows point from a bead to the beads that wait on it.
  <bead> --> <bead>
```

| Status | Item | Provides or proves | Confirm |
|---|---|---|---|
| **<Status>** | <plain name> (<bead id>) | <what it provides or proves> | [plan.json](plan.json) |

- **<plain name> (<bead id>):** <note>

## Sources

| File | Holds |
|---|---|
| [report.md](report.md) | recon's one-screen summary |

## Terms

- **<term>:** <meaning, one sentence.>
