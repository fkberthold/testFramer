<!--
BUILD.md template. The rules for all three docs are in
.claude/skills/framer-run/docs.md. Read them first.

Writer: docs-render.py alone (testFramer-y7n.4). It renders
.framer/BUILD.md whole from skills/framer-run/layouts/BUILD.json,
.framer/docs/facts.json and the docs agent's prose records, after Frank's
go and at each merge, read and record. Nobody edits the markdown. This
template is the shape docs-check holds the render to.

Sources: plan.json, gate-log.md (gate-log.sh queue, capabilities first), explain/<id>.md, bd show <id> --json (status, metadata read_depth,
read_seconds, read_lines, merged_minute, claimed_minute), briefs/<id>.md, the newest
logs/<id>-red.log and logs/<id>-gate.log (run-log.sh --latest <id>-gate),
the merged code on main, harness/results/summary.json, gain.md, gain/,
harness/TRACE.md, reserve.tsv and reserve.log from framer.sh reserve.

Keep every ## section in this order, and each table's columns as they are.
Drop this comment. Replace each <angle> placeholder. A section with nothing
to show keeps its heading and says so in one line, with no table.
-->
# Build: <SUT name> harness

| Status | Item | Fact | Confirm |
|---|---|---|---|
| **<Status>** | <Item> | <one fact with counts> | [<file>](<path>) |

- **<Item>:** <What the row doesn't say: themes with counts, evidence, why it matters.>

**Why it matters:** <one or two sentences.>

## Bead graph

<One sentence: how many beads, merged, in progress and skipped.>

```mermaid
flowchart LR
  %% Arrows point from a bead to the beads that wait on it.
  <bead> --> <bead>
```

## Harness layers

<One sentence: one command runs every layer, and how tests reach the SUT.>

```mermaid
flowchart TD
  run["harness/run"] --> <layer>
```

| Status | Layer | Tool | Tests | Checks | Confirm |
|---|---|---|---|---|---|
| **<Status>** | <layer> | <tool> | <n> | <entry ids> | [<file>](<path>) |

- **<layer>:** <What its tests drive, and why the layer exists or was skipped.>

## Beads

<One sentence: merged, reworked, deferred and skipped counts.>

| Status | Item | Proves | Checks | Tests | Confirm |
|---|---|---|---|---|---|
| **<Status>** | <plain name> (<bead id>) | <what it proves> | <entry ids> | <n> | [brief](briefs/<bead id>.md), [gate log](logs/<bead id>-gate.log) |

- **<plain name> (<bead id>):** <Design choice, rework, or what the brief guessed.>

## Read queue

<One sentence: how many beads merged on their own, and how many of them Frank has read. Say read <id> or rework <id> <why>.>

| Status | Item | Merged at minute | Proves | Confirm |
|---|---|---|---|---|
| **<Unread or Read>** | Capability: <plain name> (<bead id>) | <n> | <the first sentence of explain/<bead id>.md> | [brief](briefs/<bead id>.md), [gate log](gate-log.md) |
| **<Unread or Read>** | <plain name> (<bead id>) | <n> | <the brief's Proves line> | [brief](briefs/<bead id>.md), [gate log](gate-log.md) |

- **Capability: <plain name> (<bead id>):** Summary: <explain/<bead id>.md whole, or Summary pending [claude]>
- **<plain name> (<bead id>):** <The brief's Break and Guesses in a sentence or two, and any concern the checks raised.>

## Seen failing

<One sentence: how many breaks went red, by theme with counts.>

| Status | Item | Break | Red message | Confirm |
|---|---|---|---|---|
| **Red** | <plain name> | <the planted break> | <the failing line> | [log](logs/<bead id>-red.log) |

- **<plain name>:** <The theme of the break, and why that red proves the test can fail.>

## Tests, key lines

**<plain name>, <entry ids>.** <One sentence.> [<file>:<a>-<b>](../harness/<path>#L<a>-L<b>)

```python
<the asserting lines, with ... for gaps>
```

## Shared setups

<One sentence: how many shared setups tests take their setup from.>

| Status | Setup | Provides | Confirm |
|---|---|---|---|
| **<Status>** | <plain name> (<bead id>) | <functions or fixtures> | [<file>:<line>](../harness/<path>#L<line>) |

- **<plain name> (<bead id>):** <note>

## Coverage gain

<One sentence from gain.md line 3. Before wrap: measured at wrap.>

| Status | Run | Lines | Percent | Confirm |
|---|---|---|---|---|
| **Done** | Before: the SUT's own tests | <covered> of <statements> | <n>% | [gain.md](gain.md) |
| **Done** | Harness alone | <covered> of <statements> | <n>% | [gain.md](gain.md) |
| **Done** | After: both | <covered> of <statements> | <n>% | [gain.md](gain.md) |
| **Found** | Gain | <+n> lines | <+n> points | [gain.md](gain.md) |

- **Before: the SUT's own tests:** <How it was measured, or no tests, so 0%.>
- **Harness alone:** <How harness/run ran under coverage.>
- **After: both:** <Combined by the tool, or counted from both runs' missing lines.>
- **Gain:** <Where the new lines are, or why there are none.>

### Per risk module

| Status | Module | Before | Harness alone | After | Gain |
|---|---|---|---|---|---|
| **<Status>** | `<module>` | <covered of statements, n%> | <covered, n%> | <covered, n%> | <+n> |

- **`<module>`:** <What the module does, and which risk rank it carries.>

### Branches

<One sentence from gain.md's Branches line. Before wrap: measured at wrap.>

| Status | Run | Branches | Percent | Confirm |
|---|---|---|---|---|
| **Done** | Before: the SUT's own tests | <covered> of <branches> | <n>% | [gain.md](gain.md) |
| **Done** | Harness alone | <covered> of <branches> | <n>% | [gain.md](gain.md) |
| **Done** | After: both | <covered> of <branches> | <n>% | [gain.md](gain.md) |

- **Before: the SUT's own tests:** <Measured with branches at recon, or not measured.>
- **Harness alone:** <The branch count the harness takes both ways.>
- **After: both:** <Combined by the tool, or counted from both runs' missing branches.>

### Mutation on the risk modules

<One sentence: killed before and after, or no mutation baseline.>

| Status | Module | Mutants scored | Killed before | Killed after | Newly killed |
|---|---|---|---|---|---|
| **<Status>** | `<module>` | <n> | <n, n%> | <n, n%> | <+n> |

- **`<module>`:** <Survivors by theme with counts.>

## Why each test exists

<One sentence: the driver tally from harness/TRACE.md. Before wrap: measured at wrap, with no table.> [TRACE.md](../harness/TRACE.md)

| Status | Stake | Tests | Mutants killed | Reruns | Confirm |
|---|---|---|---|---|---|
| **<Status>** | <stake n: its line, or no stake: driver kind> | <n> | <n of n sampled in `<module>`> | <passed of runs> | [TRACE.md](../harness/TRACE.md#by-stake) |

- **<stake n: its line, or no stake: driver kind>:** <What these tests prove for the stake.>

## Gaps and skips

<One sentence: skipped, deferred and dropped counts, and open risks.>

| Status | Gap | Fact | Confirm |
|---|---|---|---|
| **<Status>** | <gap> | <fact> | [<file>](<path>) |

- **<gap>:** <Why it was left, and what it would take.>

## Reserve

<The estimate rule, the first line framer.sh reserve prints, then one sentence: reserve beads pulled, merged and left.>

| Status | Item | Rank | Estimate | Fact | Confirm |
|---|---|---|---|---|---|
| **<Status>** | <plain name> (<bead id>) | <n> | <n> min | <in reserve with its reason, pulled, merged, or started, not finished> | [queue](reserve.tsv) |

- **<plain name> (<bead id>):** <What it would prove, and why the cut left it out.>

Pulls, each line as `reserve.log` holds it:

```text
<pulled in <title> at T+<n>, estimate <m> min, <k> left>
```

## Merge timeline

<One sentence: when the first and last merges landed against the stop.>

```mermaid
gantt
  %% Minutes after BUILD_START. Each bar runs from the worker's commit to the merge.
  dateFormat m
  axisFormat T+%M
  section Beads
  <bead> :<start>, <end>
```

| Status | Done at minute | Merged at minute | Item | Review | Merge |
|---|---|---|---|---|---|
| **<Status>** | <n> | <n> | <plain name> | <read depth, seconds, lines> | `<commit>` |

- **<plain name>:** <What Frank read, and any rework.>

## Sources

| File | Holds |
|---|---|
| [guide.md](guide.md) | the harness guide, rewritten after each merge |

## Terms

- **<term>:** <meaning, one sentence.>
