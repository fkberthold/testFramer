# Docs from data (testFramer-y7n)

RECON.md, BUILD.md and PRESENT.md become build outputs. Scripts write the
facts, agents write prose as records that cite those facts, and one renderer
turns both into markdown. Nobody edits the markdown. A fact that changes
under a prose record marks that record stale, and the doc check fails at
wrap while any record is stale or false.

Decision [frank 2026-12-07]. Frank approved this design the same day, with one prose record per short paragraph.

## Files

All under `.framer/docs/`.

| File | Writer | Holds |
|---|---|---|
| `facts.json` | `facts.py`, rerun at every doc event | every value a doc shows, keyed, with its source |
| `prose/RECON.json`, `BUILD.json`, `PRESENT.json` | the docs agent, through `prose.py` | every sentence a doc shows that a script can't write |
| `stale.tsv` | the renderer | prose records that are stale or false, and why |
| `skills/framer-run/layouts/<DOC>.json` | the rig | each doc's sections in order, its tables and its prose slots |

The layouts replace `.framer/templates/<DOC>.md`. Fixed wording that's the
same in every run (a row note like "From gain.md's line table") lives in the
layout, written by us, not by a run's agent.

## Facts

`facts.py` reads the run's files and beads and writes every fact fresh. It
never merges with the old file, so a fact whose source vanished is gone.

```json
{
  "gain.lines.delta": {
    "value": 115, "unit": "lines",
    "source": "gain.md", "at": "gain.md:3", "from": "gain.sh"
  },
  "gain.module.__main__.gain": {
    "value": 0, "unit": "lines",
    "source": "gain.md", "at": "gain.md:17",
    "subject": "sut/Whatsapp_Chat_Exporter/__main__.py",
    "label": "`__main__.py`", "alias": ["CLI", "command line"]
  },
  "gain.module.android_handler.gain": {
    "value": 87, "unit": "lines",
    "source": "gain.md", "at": "gain.md:16",
    "subject": "sut/Whatsapp_Chat_Exporter/android_handler.py",
    "label": "`android_handler.py`"
  }
}
```

- **Key:** dotted, stable across runs, subject in the key.
- **Value:** a number, string, bool or list. Never prose.
- **Source:** the file and line or JSON path it came from.
- **Unknown:** a missing input gives `"value": null, "why": "..."`.
- **Subject and alias:** a SUT file or test a fact is about.

`facts.py` reads gain.md's tables today. Better is to have gain.sh,
trace.py, explore.py and survivors.py each write a facts fragment, and
`facts.py` only gather them. I'd do that per source as each is touched.

## Prose

Each record is one sentence or short paragraph in one slot.

```json
{"id": "why", "slot": "What the harness added/why",
 "text": "The harness adds {gain.lines.delta} lines. Most of it is {gain.module.android_handler.label}, +{gain.module.android_handler.gain}.",
 "rests_on": {"gain.lines.delta": 115, "gain.module.android_handler.gain": 87,
              "gain.module.android_handler": "sut/Whatsapp_Chat_Exporter/android_handler.py",
              "gain.module.__main__.gain": 0},
 "claims": [{"kind": "most", "a": "gain.module.android_handler.gain", "of": "gain.lines.delta"}],
 "at": "2026-12-07T04:41:00Z"}
```

- **text:** `{key}` renders the fact's current value, `{key.label}` its label.
- **rests_on:** every fact the sentence leans on, with the value it read.
- **claims:** checkable shapes of what the sentence says about the data.
- **prose.py write** fills `rests_on` from `facts.json` itself, so an agent
  can't record a value it didn't read.

### Rules the check enforces on text

1. A digit in text outside `{...}` fails, except in a quoted code span.
2. Every `{key}` in text is in `rests_on`.
3. A fact's subject, label or alias in plain text fails unless that fact is
   in `rests_on`. "CLI" in text with no `__main__` fact cited fails.
4. Each slot the layout marks `about: data` needs at least one claim.

### Claim kinds

A small fixed set, each a few lines in `prose.py`:

| Kind | Holds when |
|---|---|
| `most: A, of: T` | A is over half of T |
| `largest: A, among: [B, C]` | A beats each of B, C |
| `zero: A` / `nonzero: A` | A is 0, or isn't |
| `gt: A, than: B` | A is over B |
| `eq: A, to: B` | A equals B |
| `range: A` | A is a range, not a point |

Claims are what make a false sentence fail when it's written, not only when
its facts change later. The text stays English. The claim is the part a
script can hold to the data.

## Staleness

A record is **stale** when any `rests_on` key's current value differs from
the recorded one or the key is gone. It's **false** when a claim fails on
current facts. The renderer does three things for either:

1. Renders the sentence with current values and a marker:
   `Stale: gain.module.__main__.gain was 0, now 41. Rewrite queued.`
2. Writes the record to `stale.tsv` with the changed keys.
3. Queues it for the docs agent. Its rewrite goes through `prose.py write`,
   which records the new values.

During build stale prose is allowed and shown. At wrap `docs-check` fails
while `stale.tsv` has a row. The docs budget cut writes a `cut: true`
record whose rendered text says so, rather than leaving the stale one.

## Render

`docs-render.py` becomes the only writer of the three docs. Each run it
reads the layout, `facts.json` and the prose files, builds every table from
facts, places each prose record in its slot, writes the markdown whole and
writes `stale.tsv`. An empty slot renders `Pending [slot name]` and counts
as stale at wrap. The viewer keeps reading the markdown as now.

The checks that compare doc numbers with gain.md, recon/coverage.md and
gate-log.md mostly go away. A table built from facts can't drift from them.
What's left to check is the prose rules above, links and the layout.

## Worked example: run 12's false line

Run 12's PRESENT.md, What the harness added, line 72:

> The old suite covered 746 lines. The harness alone covers 350, and 115
> more lines run with it, mostly the CLI argument checks and the Android
> export path.

Run 12's gain.md, Per risk module:

| Module | Gain |
|---|---|
| `android_handler.py` | +87 |
| `__main__.py` | +0 |
| `data_model.py` | +16 |
| `ios_handler.py` | +0 |

**Under this design the agent can't write it as is.**

- Rule 1 rejects 746, 350 and 115 typed as digits.
- Rule 3 rejects "CLI", an alias of `__main__.py`, unless the record cites
  `gain.module.__main__.gain`.
- Citing it, the honest claim is `most: android_handler of delta`
  (87 of 115). The sentence's "mostly the CLI" would need
  `largest: __main__` or `nonzero: __main__`, and both fail on 0.

The agent ends up with the record in the Prose section above, rendered:

> The harness adds 115 lines. Most of it is `android_handler.py`, +87.

**Then a fact changes.** The 7qn and .180 fix counts subprocess coverage, so
harness tests that run the CLI now credit `__main__.py`. Say gain.md now
reads `__main__.py` +41 and the delta 156.

- `gain.lines.delta` 115 to 156 and `__main__.gain` 0 to 41 differ
  from `rests_on`, so the record is stale.
- The claim still holds (87 of 156 is over half), so it isn't false.
- The page shows "The harness adds 156 lines. Most of it is
  `android_handler.py`, +87." with the stale marker naming both keys.
- `docs-check PRESENT` fails at wrap until the agent rewrites it, say to
  "Most is `android_handler.py`, +87, then the CLI, `__main__.py`, +41."
  with a new claim `largest: android_handler among [__main__, data_model]`.

Had the fix pushed `__main__.py` to +90 and the delta to 193, the `most`
claim would fail too (87 of 193), and the record would be false as well as
stale. `tests/docs_data.bats` runs this example.

## Scope and order

1. `facts.py` over gain.md, trace, survivors, gate-log, reserve and beads.
   Proof: facts for run 12's three checkpoints match the files.
2. `prose.py` (write, check, claims) and the layout format.
3. PRESENT on the new renderer first, since its prose went most wrong.
4. BUILD next. Its tables are mostly scripted already.
5. RECON last, the largest. Pick briefs render from picks.md, and the
   stakeholder rows from recon's entries, so both become facts.
6. The skills and the docs agent's brief change to write prose only.

Acceptance is y7n's: replay run 12's merge-6-pending, pre-wrap and after-wrap,
show every table matches its source, flip one fact and see its prose go
stale, then a fresh cold read.

## Built differently from the sketch

- **JSON, not YAML.** The VM's Python has no YAML library, and a Scala
  SUT's devbox won't either. Agents only write through `prose.py`, so the
  format is the script's concern. The records keep the fields above.
- **Layouts live with the rig,** in `skills/framer-run/layouts/`, so a
  replay of an old checkpoint renders with the current layout.
- **Counts as words fail too.** "two SUT bugs" slipped past the digit rule
  in the first try.
- **Code lines are facts.** A `code=PATH#La-Lb` field rests on a hash of
  those lines, so a quote or talking point goes stale when the test changes.
- **One name per quantity (testFramer-1mq.14).** `canon.py` lists each
  count with one fact key and one name: mutants made, run, left out and
  scored, tests against test runs, beads planned against beads in all.
  A page section gives one canonical count and the rest as its breakdown.
  docs-check and `report.py check` fail when a canonical count reads as
  two numbers, across the docs, the report page and Explore. The quantstats
  export had shown 1607, 1620 and 3074 as one base.
- **Parts name their whole (cold-read panel 2).** A record that cites two or
  more parts of the line gain must cite the rest or carry a `sum A,B to T`
  claim. demo-qs-2 said +16 lines were +12 and +2. A `code` or `show` cite of
  a markdown file's line 1 fails, since a title holds no fact. The count
  check also covers distinct probes, survivors still alive, gain.md's
  function row and worker reports, and `check_facts` holds survivor kills,
  line gain parts and the decision rows to their totals.
