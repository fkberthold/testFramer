# The Explore tree

Every Explore view reads one language-neutral tree, and nothing else. The
tree runs project > group > file > function > line and branch. Each level
carries its own totals for coverage and mutants, so a view can show any
level without adding up the one below. `schema.json` in this directory is
the contract, and `check.py` holds a document to it.

Two writers fill the tree:

- A **connector** turns one coverage report into a coverage document.
- `../explore.py` merges the before, harness and after documents with the
  rig's mutants, tests, stakes and notes into the full tree.

## Levels

| Level | What it is | Where it lives |
|---|---|---|
| project | the SUT | `tree.json` |
| group | a package, directory, workspace, module, project or namespace | `tree.json` |
| file | one source file | `tree.json` (totals), its group's chunk (detail) |
| function | a function or method, with its first and last line | the chunk |
| decision and arm | the function's outline: if and else arms, loops, try, cases, early exits | the chunk |
| line and branch | hit or missed lines, branches per line | the chunk |

The group follows the language, and `groups.py` holds the rules. A
connector whose report names packages, such as Cobertura or JaCoCo, keeps
the report's names.

| Language | Group | Kind |
|---|---|---|
| Python | dotted path of the file's dir, less a `src/` root | package |
| Java, Kotlin, Scala | the `package` line, else the dir under `src/main/java` | package |
| Go | the file's dir | package |
| JS, TS | the nearest `package.json` below the SUT root, by name | workspace |
| JS, TS with no workspace | the file's dir | directory |
| C#, F#, VB | the nearest `.csproj`, else the `namespace` line | project, namespace |
| anything else | the file's dir | directory |

## Documents

Every document has `"schema": "explore-tree/1"` and a `kind`.

**coverage**, from a connector. One report, one side.
`project.groups[].files[]` holds each file's `lines` (`hit`, `miss`),
`branches`, `functions` and `totals`. `hit` is null when the report keeps
only missed lines, as `cov2tsv.sh` output does.

**index**, `.framer/viewer/explore/tree.json`. The project and its groups,
each with `totals` and file summaries, plus `tests`, `expectations`,
`stakes`, `notes`, `measured`, `reports` and `terms`, the rig's glossary
from `layouts/terms.json` that Explore's hovers use. Each group names its `chunk`.
`code` maps each file with source, SUT or harness test file, to its line
count and functions as `[name, first, last]`. The code view and every link
to it read this map (`../coderefs.py`, testFramer-1mq.13).

**group**, `.framer/viewer/explore/groups/g<n>-<hash>.json`. One group's
files in full: `source`, `functions`, `coverage` per side, `mutants`,
`covers` (lines per harness test), `load` and `mentions`. The name holds a
hash of the content, so a cached chunk never goes stale. The page fetches a
chunk when it zooms into the group. explore.py writes chunks first and the
index last, and keeps the chunks the previous index named, so a page one
poll behind still finds its own.

## Fields

`totals` on every node:

- `lines.before`, `lines.harness`, `lines.after`: `[covered, total]` or null
- `branches.<side>`: the same for branches
- `mutants.before`, `mutants.after`: counts, or null when none ran

Mutant counts hold `total`, `killed`, `survived`, `no_tests`, `other`,
`left_out` and `survived_by_class`. The class split lets the page hide
wording-only and equivalent survivors and still count them, at every level,
with one rule. `left_out` counts those on either side, so `total` less
`left_out` is the scored base gain.md and the docs use (testFramer-1mq.14).

A branch entry is `{"covered": 1, "total": 2, "missed": [13]}`, keyed by
its source line. `missed` lists the targets never taken when the report
names them (coverage.py does, LCOV and JaCoCo don't). A negative target is
an exit from the function.

A file's `structure` says where its outlines came from: `by` names the
parser and grammar versions, and `note` says why a file has none. A
function's `outline` is null when the file has none.

A mutant holds `id`, `line`, `operator`, `text`, `outcome` (before,
harness, after), `class` (before, after), `triage` and `killers`. `class`
is `equivalent` when triage flagged the survivor likely equivalent, else
triage's class. `killers` are harness test ids from `harness/trace.tsv`.

A test holds its provenance (`driver`, `proves`, `oracle`, `kind`), the
expectation `entries` and `stakes` it names, and its `footprint` per SUT
file: lines run, lines at load, lines beyond load and lines no other test
runs. null is not measured yet.

## Branch outline

Each function in a chunk carries its decisions, so the file view can draw
a branch tree and show at a glance that the error branch never ran.
`outline.py` reads them with tree-sitter, and `branchtree.py` marks each
arm from the coverage the connectors wrote.

    python3 outline.py sut/pkg/orders.py

A decision has a `kind` (if, loop, try, switch or exit), its first and
last `line` and `end`, `head` (the header's last line), the header's
`text`, `state` per side and `arms`. An arm has a `label` (then, elif,
else if, else, no else, body, exit, try, except, catch, finally, case,
default), `at` (the clause's own line), `line` and `end` for its body,
`implicit` for an arm with no code of its own, `via`, `state` per side,
`mutants` and nested `decisions`.

| Arm state | Means |
|---|---|
| taken | a line of its own ran, or the branch counts say so |
| not-taken | its decision ran but this arm didn't |
| unreached | its decision never ran |
| unknown | neither its lines nor the branch counts settle it |
| null | that side isn't measured yet |

An arm with lines of its own reads them (`via: lines`). An implicit arm,
or a body on its test's own line, reads the branch counts on the test
line (`via: branches`): coverage.py arcs, LCOV BRDA, Cobertura condition
coverage and JaCoCo counters all fill them. A Go cover profile has no
branch level, so Go arms read lines only.

`weak` names what the outline can't split: and/or in a condition,
try/finally, and switch or match cases. The view adds that span's
per-line branch markers and says why.

Mutants pin to the innermost decision header or arm that holds their
line. Those on no decision stay on the function (`outline.mutants`), and
so do those on its last return. A mutant on a one-line `if (x) y();` pins
to the decision, since the rig's mutants carry a line but no column.

tree-sitter runs through `uv run --offline` with the wheels `outline.py`
pins: tree-sitter 0.25.2, tree-sitter-python 0.25.0,
tree-sitter-javascript 0.25.0, tree-sitter-typescript 0.23.2 and
tree-sitter-go 0.25.0, checked 2026-12-04 on Python 3.13. With no uv cache,
or `FRAMER_OUTLINE=off`, every outline is null, `measured.outline` is
false, and the view shows per-line branch markers.

## Mutation reports

The rig's mutation interchange format is the mutation testing elements
report schema, the JSON Stryker writes. `mte/` holds a copy of version
3.9.0 with its Apache-2.0 license, and `mte/VERSION` says where it came
from. `mte.py` reads and writes it.

    python3 mte.py from-mutmut . after --out .framer/logs/mutation/after/mutmut.json
    python3 mte.py check .framer/logs/mutation/after/mutmut.json
    python3 mte.py read reports/mutation/mutation.html

| Tool | Report | Read as |
|---|---|---|
| StrykerJS (JS, TS) | `reports/mutation/mutation.json`, `mutation.html` | JSON, or the HTML's `app.report` |
| Stryker.NET (C#) | `StrykerOutput/*/reports/mutation-report.json` [claude] unverified | JSON |
| Stryker4s (Scala) | `target/stryker4s-report/*/report.json` [claude] unverified | JSON |
| PIT (JVM) | `pit-reports/html2/report.js` from pitest-mutation-testing-elements-plugin [claude] unverified | the `.report =` object, JSON or a JS literal |
| mutmut, through the rig | `mte.py from-mutmut ROOT SIDE` | JSON |

The readers ran on StrykerJS 10.1.1 output from fixtures/sut-lib and on
the Stryker.NET, Stryker4s and PIT samples mutation-testing-elements
publishes (tests/mte.bats). The report paths marked unverified come from
the tools' docs, not from a run.

explore.py reads any of them from `.framer/logs/mutation/<side>/`, where
side is before, harness or after, beside `gain/mutants-*.tsv`. A report
status maps to the rig's outcome: Killed is killed, Survived survived,
NoCoverage no-tests, Timeout timeout, CompileError (BuildError in older
Stryker.NET) compile-error, RuntimeError runtime-error, Ignored (Skipped)
ignored and Pending pending. The mutant's `text` is its source line with
the replacement in place, when the location sits on one line.

The schema has no survivor class or triage, and its `killedBy` may hold
only the first test that failed. The rig adds both under an `x-framer` key,
which `mte/x-framer.schema.json` defines and readers that don't know it skip:

- on the report: `version` "1", `side`, `tool`, and `killsMeasured`
- on a mutant: `class`, `triage`, `killedByAll` and `outcome`

`class` is behavior, documented-message, wording-only, equivalent or null.
`triage` is the row from `survivors-<side>.tsv`. `killedByAll` is true when
harness/trace.tsv ran each killed mutant against every test, so `killedBy`
lists every test that kills it. `outcome` keeps mutmut's own word.
`thresholds` holds Stryker's defaults (80, 60) only so the report
validates. The rig doesn't read them.

## Connectors

One small script per format, each in this directory. Each one reads a
report and writes a coverage document to stdout or `--out`:

    python3 lcov.py coverage/lcov.info --base sut > lcov.tree.json
    python3 check.py lcov.tree.json

| Script | Format | Comes from |
|---|---|---|
| `coveragepy.py` | coverage.py JSON | `coverage json` |
| `lcov.py` | LCOV tracefile | c8, Istanbul, nyc, Node's test runner, gcov, grcov, cargo-llvm-cov |
| `cobertura.py` | Cobertura XML | `coverage xml`, coverlet, ReportGenerator, PHPUnit |
| `jacoco.py` | JaCoCo XML | the JaCoCo Maven and Gradle plugins and CLI |
| `goprofile.py` | Go cover profile | `go test -coverprofile`, `go tool covdata textfmt` |

`--base` is the SUT root. Report paths under it become relative, and the
language rules read files there to pick groups. explore.py picks the
connector by content, so a report can keep the name its tool gave it.

### A format with no connector

Write `<format>.py` beside the others. It defines `parse(text, base)`,
which returns file records and a timestamp or None, and ends with
`sys.exit(treebuild.main(parse, "<format>", __doc__))`. `treebuild.py`
says what a record holds. Run it on a real report, then run `check.py`
on its output until it prints `ok`. Put the output in
`.framer/logs/coverage/` or `.framer/logs/gain/` as `<name>.tree.json`,
and explore.py reads it as written. framer-research-tool's skill gives the
steps for proposing the connector back to the rig.

Mutants and tests come from the rig's own files, `gain/*.tsv`,
`survivors-*.tsv` and `harness/trace.tsv`, and from mutation reports
(above).
