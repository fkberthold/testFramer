# The verbs: one script per action a run takes

This is the standard every run's scripts keep (docs/design/scripts.md,
testFramer-2fw). Each action a run takes on the SUT or the harness has one
verb. A verb is an executable at `.framer/scripts/<verb>` in the working
repo. Recon writes it for the repo at hand and proves it before anything
uses it. Every caller in the rig, and every agent, calls the verb and never
the tool behind it. The contract below is the same in every repo. Only the
body differs.

## The twelve verbs

| Verb | Call | Out | Exit |
|---|---|---|---|
| install-deps | `<tree> [--harness] [--extra CMD]... [--system PKG@VER]... [--out DIR]` | `DIR/install.log`, `DIR/tools.tsv` (tool, path, version, inside-root) | 0 ok, 1 failed, 2 not measured (a stale lock says so) |
| start-sut | `[--name N] [--stop \| --check]` | `.framer/test.env`, `.framer/logs/verbs/start-sut/sut.state`, logs | 0 after the ready check and a content probe |
| run-suite | `<tree> [--ids FILE \| --files F...] [--slow] [--out DIR]` | `DIR/junit.xml`, `DIR/result.tsv` (id, status, seconds), `DIR/run.log` | 0 pass, 1 failures, 2 can't collect, 75 locked, 124 timeout |
| cover-suite | `<tree> [--ids FILE] [--harness] [--combine DATA]... --out DIR` | the tool's report, `DIR/cov.tsv` in cov2tsv's form, a `SUBPROCESS:` line | 0 with a non-empty TSV, 2 not measured |
| cover-test | `TEST_FILE TEST_NAME OUT` | the report at OUT, JUnit at `$HARNESS_JUNIT` (default `OUT.junit.xml`) | 0 when the JUnit shows the test ran and the report names a `sut/` file |
| run-layer | `<layer> [--ids FILE \| --files F...]` | JUnit at `$HARNESS_JUNIT` | 0 pass or no tests, 1 failures |
| lint-files | `[--format] F...` | the log on stdout, ending `lint: pass\|fail\|none` | 0 pass or none, 1 fail |
| list-mutants | `<copy> <targets.txt> --until EPOCH [--out DIR]` | `DIR/catalog.tsv` (id, file, line, kind, change), `DIR/gen.tsv` | 0 when a target generated |
| mutate | `<copy> [--tests sut\|harness] [--test-ids FILE] [--preflight \| --results] ID...` | `id TAB status` lines on stdout | 0 the batch ran, 3 the baseline failed, with the failing test ids |
| apply-mutant | `MUTANT MUTANT_FILE TREE` | the edited `TREE/MUTANT_FILE` | 0 applied, 2 refused |
| invoke-sut | `--cli ARGS \| --call EXPR \| --http REQ \| --query Q [--log ID]` | a log with the exit, stdout, stderr, files and a `Ran:` line | the SUT's exit |
| read-contracts | `<path>` | signatures and doc comments on stdout | 0, optional |

cover-test's TEST_FILE is any path from the working repo root: `harness/...`,
`sut/...`, or a bead worktree's `.framer/wt/<id>/harness/...`, since
dup-check runs a bead's new tests from its worktree. A body that refused the
worktree path in smoke run ts-smoke-1 sent every test bead to a live read.

`DIR` defaults to `.framer/logs/verbs/<verb>/` for install-deps and
run-suite, and to `.framer/logs/mutation/` for list-mutants, where the
mutation lane keeps its files. A bad call, such as a missing argument,
exits 64 with the call line on stderr. That's a caller's bug, never a
measure.

mutate's statuses are the words `mutants.sh rows` reads: killed, survived,
no-tests, timeout, compile-error, runtime-error, ignored, and not-checked
for a mutant that never ran. A tool's other words pass through in the same
form, such as mutmut's segfault, suspicious, skipped, caught-by-type-check
and check-was-interrupted-by-user. `--preflight` runs the chosen tests once,
unmutated, and prints `preflight TAB pass` or exits 3 with the failing ids,
and when the caller sets `JUNIT` it writes their JUnit there, which
mutinc.sh's per-merge preflight reads (java-smoke-1's written PIT preflight
wrote none, and every per-merge job failed).
`--results` prints the stored statuses without running anything. On exit 3
the first line is `preflight TAB fail` or `baseline TAB fail`, then a line
for each failing test as pytest prints it, `FAILED <test id> - <why>` or
`ERROR <test id> - <why>`, the form deselect-loop.sh reads. A `--tests`
the copy isn't set up for is not measured. stdout holds only these lines,
and the tool's own output goes to stderr, so a caller that merges the two,
as mutbatch.sh does, still reads the tool's baseline text.

`--test-ids FILE` runs the given mutants against only the tests FILE
names, one `file::name` a line as the kill check has them, with `file`
from the working repo root, as `harness/unit/BTest.java::adds`. A JVM
test's class is its package line and its file name, not its path: a
harness layer can hold its tests flat, as java-smoke-1's and
java-smoke-2's did, and java-smoke-2's written mutate looked only under
`harness/<layer>/src/test/java`, so every kill check read not measured.
Each status is those tests' alone: killed when one of them failed under the
mutant, survived or no-tests when none did, even if a test outside FILE
would kill it. A body that can't narrow to those tests, or can't find one
of them, exits 2 with not measured, never no-tests. lib.sh says so for any
body whose `verb_body` never reads `V_TEST_IDS`, so a body written before
the flag can't run every test and call that a kill. A `--test-ids` run is a
probe: it leaves what `--results` prints as it was. With `--preflight` it
runs only those tests, unmutated. With `--results` it is a bad call.

The kill check and the kill trace use it when apply-mutant can't exist, as
for PIT, which mutates bytecode and edits no source (testFramer-2fw.14).
`verbs.sh kill-mode ROOT` prints `apply` when apply-mutant, or the old
`.framer/kill-apply`, gives a command, `mutate` when recon wrote
apply-mutant missing and mutate present, else `none`. With `mutate`,
`trace.sh kills --mutate COPY` copies the mutation copy beside its
worktree, puts the ref's `harness/` in it, and calls mutate once a test,
with that test alone in FILE and every candidate mutant as an ID. A status
line names no killer, so one test a call is how a kill gets its test. Its
rows are the ones the apply path writes.

install-deps' tree is a checkout, with `sut/` and `harness/`, or a copy
with the SUT at its root and the harness in `harness/`. It installs the
SUT's packages in the SUT's folder, and a Python venv at `<tree>/.venv`,
then runs each `--extra` there, where CI ran its install lines. With
`--harness` the harness's own packages go to `<tree>/harness/results/deps`
(`deps/py` for Python), never into the SUT's install. run-layer reads them
there and installs nothing, so a harness pin not installed as it stands is
not measured. run-layer sets each harness/run variable its caller didn't
and sources the `env.sh` files outside harness/run. Its JUnit's
`classname` is the test file's path dotted, without its extension, as
`harness.unit.a.test`, so the trace tells two tests of one name apart.
`--files` outside the layer is a bad call. `--ids` outside it are left out,
so one ids file serves every layer.

## Rules every verb keeps

1. **One id a mutant, from one catalog.** `catalog.tsv` is the only source
   of mutant ids, and every consumer joins on it. An id is the same on
   every run. A tool whose own ids already are, such as mutmut's
   `pkg.mod.x_func__mutmut_3`, keeps them. A tool that numbers its mutants
   afresh each run gets `<path under sut>#<line>:<col>:<kind>:<n>`, as in
   `lib/mocompiler.js#13:33:BlockStatement:0`, with `n` counting the
   file's mutants by start line, start column, end line, end column, kind
   and replacement. StrykerJS takes that form. Stryker4s keeps
   `stryker.py`'s `path:line:col:n`.
2. **Paths are relative to `sut/` or `harness/`** in every report a verb
   writes. The verb rewrites the tool's paths before it writes. Nothing
   downstream rewrites them.
3. **A verb that can't run on this repo exits 2** with one line,
   `not measured: <why>`, on stdout. The measures and reports carry that
   line as the reason. Nothing improvises a substitute.
4. **A verb never changes `sut/`.** It works in a copy or in the tree the
   caller names.
5. **A verb installs nothing it doesn't own.** install-deps installs.
   run-layer, run-suite, cover-test and mutate run what's there.

## Where the scripts live in a run

```
.framer/scripts/
  INDEX.md            every verb: present or missing, its call, its tool, why
  <verb>              the executable callers run
  <verb>.manifest     how recon made it and proved it
  <verb>.env          optional: this repo's settings for a shipped body
  <verb>.proof        optional: the arguments of one proving call, one a line
```

A run without `INDEX.md` has no scripts yet, and a verb with no manifest
hasn't been written: callers then do what they did before the verbs. A
present verb is called. A missing one reads not measured with its why.
`verbs.sh path ROOT VERB` tells a caller which (exit 0, 1 or 2).

Two recon agents write the verbs. The mutation run writes list-mutants,
mutate and apply-mutant, since it picks the tool and builds the copy they
run in. Recon's scripts step writes the rest (testFramer-2fw.5).

A verb's script is one of three kinds:

- **Shipped:** a wrapper that runs `.claude/skills/framer-verbs/<verb>/<tool>.sh`
  with this repo's settings in `<verb>.env`. The rig tests those bodies
  against fixtures. `verbs.sh ship` writes the wrapper.
- **Written:** the verb's template from `templates/<verb>` with this repo's
  commands in its `verb_body`. Recon writes it from the language profile's
  records when the rig ships no body for the tool. `verbs.sh new` copies the
  template.
- **Missing:** the template with a body that says why, so every call exits
  2 with `not measured: <why>`. `verbs.sh missing` writes it.

## The manifest

One `key: value` a line:

```
verb: cover-test
status: present
tool: node
body: shipped cover-test/node.sh
facts: .framer/recon/tests.md, .framer/conventions.md
records: profiles/javascript.md Tools: node --test coverage
proof: .framer/scripts/cover-test --self-test
proof-result: pass harness/unit/a-test.js "adds" named sut/lib/a.js
proved: 2026-12-11T18:00:00Z
```

A missing verb has `status: missing` and `why: <reason>`. `verbs.sh index`
builds `INDEX.md` from the manifests. `verbs.sh check` reads every script,
manifest and the index and names what disagrees.

## Proving a verb

`<verb> --self-test` runs the call in `<verb>.proof` and judges it by the
verb's own rule, then prints one line, `proof: pass <detail>` or
`proof: fail <detail>`, and exits 0 or 1. With no `.proof` file it fails
with `no proof call`.

| Verb | Passes when |
|---|---|
| install-deps | exit 0 and `tools.tsv` lists a tool |
| start-sut | exit 0 |
| run-suite | exit 0 or 1, and `result.tsv` has a row |
| cover-suite | exit 0 and `cov.tsv` has a row |
| cover-test | exit 0 and the report names a `sut/` file |
| run-layer | exit 0 or 1 |
| lint-files | the output ends with a `lint:` line |
| list-mutants | exit 0 and every `catalog.tsv` row has five fields |
| mutate | exit 0 and an `id TAB status` line |
| apply-mutant | exit 0 and the file differs from git's copy, which it then restores |
| invoke-sut | the log has a `Ran:` line |
| read-contracts | exit 0 and output |

## For agents

Your brief lists this run's verbs from `.framer/scripts/INDEX.md`. Use the
verb for its action. If an action you need has no verb, or its verb is
missing, raise a block naming the action. Never write a script that does a
verb's job, and never call the tool behind a verb yourself.
