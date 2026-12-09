<!--
PRESENT.md template. The rules for all three docs are in
.claude/skills/framer-run/docs.md. Read them first.

Writer: framer-run, the orchestrator, alone, at wrap, after gain.md and
the final BUILD.md. It's the entry point for the dialogue after the build.
guide.md and questions.md stay as the full source. This file condenses them.

Sources: BUILD.md, RECON.md, guide.md, questions.md, gain.md,
harness/TRACE.md, harness/results/summary.json, expectations.md, reserve.tsv, gate-log.md (gate-log.sh counts), the code on main. Run each
command in Start it before writing its expected output.

Keep every ## section in this order, and each table's columns as they are.
Drop this comment. Replace each <angle> placeholder. A section with nothing
to show keeps its heading and says so in one line, with no table.
-->
# Present: <SUT name> harness

| Status | Item | Fact | Confirm |
|---|---|---|---|
| **<Status>** | <Item> | <one fact with counts> | [<file>](<path>) |

- **<Item>:** <What the row doesn't say: themes with counts, evidence, why it matters.>

**One line:** <the harness in one sentence, with counts.>

## Start it

<One sentence: what must be up first.>

```sh
<the commands, as run at wrap>
```

**Expected:**

```text
<the output harness/run printed>
```

| Status | Line | Why | Confirm |
|---|---|---|---|
| **<Status>** | `<command or output line>` | <why it's there> | [<file>](<path>) |

- **`<command or output line>`:** <What goes wrong without it.>

## Harness layers

<One sentence: one command runs every layer, and how tests reach the SUT.>

```mermaid
flowchart TD
  run["harness/run"] --> <layer>
```

| Status | Layer | Tests | Checks | Confirm |
|---|---|---|---|---|
| **<Status>** | <layer> | <n: by theme> | <entry ids> | [<file>](<path>) |

- **<layer>:** <What its tests drive, and why the layer exists or was skipped.>

## What the harness added

<One sentence from gain.md: before, after and the gain, then what the tests check that the old suite didn't.>

| Status | Measure | Before | Harness alone | After | Gain |
|---|---|---|---|---|---|
| **<Status>** | Lines | <covered of statements, n%> | <covered, n%> | <covered, n%> | <+n> |
| **<Status>** | Branches | <covered of branches, n%> | <covered, n%> | <covered, n%> | <+n> |
| **<Status>** | Mutants killed, risk modules | <n of n, n%> | <n> | <n, n%> | <+n> |

- **Lines:** <What was measured, and where the gain is.>
- **Branches:** <Decisions taken both ways, from gain.md's Branches section, or why before wasn't measured.>
- **Mutants killed, risk modules:** <Sample, tool, survivors by theme with counts.>

| Status | Module | Lines before, after | Mutants killed before of those scored, after | Survivors left, no test written |
|---|---|---|---|---|
| **<Status>** | `<module>` | <n%, n%> | <n of n, n> | <n, by theme> |

- **`<module>`:** <What the module does, and what a surviving mutant would mean.>

## Why each test exists

<One sentence: the driver tally from harness/TRACE.md, as in "12 tests: 4 stakes, 3 survivors, 2 doc entries, 2 holes, 1 hotspot", and how many lack a block (0).> [TRACE.md](../harness/TRACE.md)

| Status | Stake | Tests | Mutants killed | Reruns | Confirm |
|---|---|---|---|---|---|
| **<Status>** | <stake n: its line, or no stake: driver kind> | <n> | <n of n sampled in `<module>`> | <passed of runs> | [TRACE.md](../harness/TRACE.md#by-stake) |

- **<stake n: its line, or no stake: driver kind>:** <What these tests prove for the stake, and what's left unkilled.>

| Status | Module | Tests | Lines, branches | Mutants killed | Confirm |
|---|---|---|---|---|---|
| **<Status>** | `<module>` | <n> | <n lines, n branches> | <n of n sampled, n of n run> | [TRACE.md](../harness/TRACE.md#by-module) |

- **`<module>`:** <Which tests reach it, and what a mutant they missed would mean.>

## Redundant tests

<Scripted from harness/trace.tsv. One sentence: how many harness tests are redundant, with no unique kill and no unique line or branch, and how many mutants can't distinguish from another test.>

| Status | Test | Kills | Unique kills | Unique lines, branches | Verdict | Confirm |
|---|---|---|---|---|---|---|
| **<Status>** | [`<test>`](viewer/index.html#explore/test/<test id>) | <n> | <n> | <n, n> | <redundant, or mutants can't distinguish it from `<test>`> | [TRACE.md](../harness/TRACE.md#redundancy) |

- **`<test>`:** <What another test already does in its place, or why the mutant set can't tell the two apart.>

## Talking points

| Status | # | Point | Show |
|---|---|---|---|
| **Say** | <n> | <the point in one sentence> | [<file>:<line>](<path>#L<line>) |

- **<n>:** <The evidence to say out loud.>

## Tests, key lines

**<plain name>, <entry ids>.** Driver: <the test's Driver line>. <One sentence.> [<file>:<a>-<b>](../harness/<path>#L<a>-L<b>)

```python
<the asserting lines, with ... for gaps>
```

## Likely questions

| Status | Question | Short answer | Code |
|---|---|---|---|
| **Answer** | <question> | <answer in a few words> | [<file>:<line>](<path>#L<line>) |

- **<question>:** <The full answer, from questions.md.>

## Gaps and skips

<One sentence: skipped, deferred and dropped counts, and open risks.>

| Status | Gap | Fact | Confirm |
|---|---|---|---|
| **<Status>** | <gap> | <fact> | [<file>](<path>) |

- **<gap>:** <Why it was left, and what it would take.>

## Reserve

<One sentence: reserve beads merged, started but not finished, and left in reserve, from framer.sh reserve.>

| Status | Item | Rank | Estimate | Fact | Confirm |
|---|---|---|---|---|---|
| **<Status>** | <plain name> (<bead id>) | <n> | <n> min | <merged, started, not finished, or left in reserve: the reason> | [queue](reserve.tsv) |

- **<plain name> (<bead id>):** <What it proves or would prove, and what it would take to finish.>

<The count line framer.sh survivors prints: survivors turned into tests, killed, accepted and left.>

| Status | Survivor | Change | Fact | Confirm |
|---|---|---|---|---|
| **<Status>** | `<mutant id>` at <file>:<line> | `<change>` | <turned into a test (bead id) and killed, survived the kill check, killed by another test, accepted: the reason, or left> | [survivors](survivors.tsv) |

## Extend it live

<One sentence: the test to add, from a skipped item, and whether these steps were rehearsed.>

**Step 1.** <step>

```sh
<command>
```

## Gate reads

<One sentence in this form, from gate-log.sh counts: <n> merged auto, <n> read live, <n> of <n> queued tests read.> [gate log](gate-log.md)

## Sources

| File | Holds |
|---|---|
| [BUILD.md](BUILD.md) | the build record |
| [RECON.md](RECON.md) | recon, the user's answers and conflicts |
| [guide.md](guide.md) | architecture, layer map, full gap list |
| [questions.md](questions.md) | every probe, with code |
| [TRACE.md](../harness/TRACE.md) | why each test exists, with its measures |

## Terms

- **<term>:** <meaning, one sentence.>
