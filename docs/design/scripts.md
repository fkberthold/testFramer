# Runs by scripts: verbs, a recon script planner, and enforcement

Status: design, 2026-12-11. Bead testFramer-own.273, epic testFramer-2fw (see
the end). The user set the direction: a run executes entirely by scripts.
Each action has one standard verb. Recon works out and writes each verb's
script for the repo at hand. Every agent is told which verbs exist and must
use them. There is no static library built in advance.

## Why

Three JavaScript smoke runs on 2026-12-10 and 11 broke on code agents wrote
at run time, and held where the rig shipped a script. The evidence is in
`handoffs/evidence-2026-12-11/`:

- `inv-a-rig-text-actions.md`: 29 places in the skills and agents where an
  agent composes commands itself, grouped into 12 verbs.
- `inv-b-run-time-scripts.md`: 22 scripts agents wrote across four runs. The
  mutation pipeline was improvised in all 3 JS runs, with 4 id schemes and
  3 kind maps, and broke in all 3. The Python run used rig scripts and held.
- `inv-c-profile-coverage.md`: what each language profile records as a
  checked command, and its gaps.

What broke, ranked: the mutation pipeline, per-test coverage
(`.framer/cover-run`), installing harness test packages, running harness
tests outside `harness/run`, layer runners that hid tests, and applying a
mutant. What held: the desk, gate checks, jobs, the watch, and every rig
script with a test fixture behind it.

## The verbs

Each verb is an executable at `.framer/scripts/<verb>` in the working repo,
written by recon for this repo. Every caller in the rig calls the verb, never
a tool. The contract is the same in every repo. Only the body differs.

| Verb | Call | Out | Done |
|---|---|---|---|
| install-deps | `<tree> [--harness] [--extra CMD]... [--system PKG@VER]...` | log, `tools.tsv` (tool, path, version, inside-root) | 0 ok, 1 failed, 2 stale lock |
| start-sut | `[--name N] [--stop \| --check]` | `.framer/test.env`, `sut.state`, logs | 0 after the ready check and a content probe |
| run-suite | `<tree> [--ids FILE \| --files F...] [--slow]` | JUnit, `result.tsv` (id, status, seconds), log | 0 pass, 1 failures, 2 can't collect, 75 locked, 124 timeout |
| cover-suite | `<tree> [--ids FILE] [--harness] [--combine DATA...] --out DIR` | report, cov2tsv-format TSV, `SUBPROCESS:` line | 0 with a non-empty TSV, 2 not measured with why |
| cover-test | `TEST_FILE TEST_NAME OUT` | report at OUT, JUnit | 0 when JUnit shows it ran and the report names a `sut/` file |
| run-layer | `<layer> [--ids FILE \| --files F...]` | JUnit to `$HARNESS_JUNIT` | 0 pass or no tests, 1 failures |
| lint-files | `[--format] F...` | log, `lint: pass\|fail\|none` | 0 pass or none, 1 fail |
| list-mutants | `<copy> <targets.txt> --until EPOCH` | `catalog.tsv` (stable id, file, line, kind, change), `gen.tsv` | 0 when a target generated |
| mutate | `<copy> [--tests sut\|harness] [--preflight \| --results] ID...` | `id TAB status` lines | 0 batch ran, 3 baseline failed with the failing test ids |
| apply-mutant | `MUTANT MUTANT_FILE TREE` | the edited file | 0 applied, 2 refused |
| invoke-sut | `--cli ARGS \| --call EXPR \| --http REQ \| --query Q [--log ID]` | log with exit, stdout, stderr, files, a `Ran:` line | the SUT's exit |
| read-contracts | `<path>` | signatures and doc comments | optional |

Rules every verb keeps:

- One stable mutant id form for every tool: `<path under sut>#<line>:<col>:<kind>:<n>`, with `n` counted the same way everywhere. `catalog.tsv` is the only source of ids. Every consumer joins on it.
- Every report path is relative to `sut/` or `harness/`, and the verb rewrites tool paths before it writes. Nothing downstream rewrites paths.
- A verb that can't run on this repo exits 2 with `not measured: <why>`. The measures and reports carry that line. Nothing improvises a substitute.
- A verb never changes `sut/`. It works in a copy or a tree the caller names.

Today's per-tool scripts become bodies behind the verbs. Python's mutmut
pipeline (`mutants.sh`, `mutbatch.sh`, `mutprep.py`, `mutapply.py`,
`mutsub.sh`, `mutinc.sh`) backs list-mutants, mutate and apply-mutant.
`stryker.py` backs them for Stryker4s and StrykerJS. `js-deps.sh` backs
install-deps for JS harness packages. `cov2tsv.sh`, `covnorm.py` and
`covunion.py` stay as the readers cover-suite and cover-test feed.

The lane-written files that already act like verbs are retired into them:
`.framer/cover-run` becomes cover-test, `kill-apply` and `kill-restore`
become apply-mutant plus git, the `INC_*` lines in the per-merge
`tool.env` become mutate and run-layer, and the Lint, Format and Narrow lines
in `conventions.md` become lint-files and run-suite's `--files`.

## The recon script planner

A new recon step, after the tools and tests lanes and before the mutation
lane, writes `.framer/scripts/`. It's a lane agent (`framer-recon-scripts`)
whose output is scripts, each proven on this repo before anything uses it.

For each verb, in this order: install-deps, run-suite, lint-files,
cover-suite, cover-test, run-layer, list-mutants, mutate, apply-mutant,
start-sut, invoke-sut.

1. Read the facts it needs: the profile's checked command records for that verb, `conventions.md`, the tests lane's proven entry point, the SUT's manifests and CI.
2. Pick a body. If the rig ships a body for this tool (`skills/framer-verbs/<verb>/<tool>.sh`), use it with this repo's parameters. Otherwise write one from the profile's records, in the verb's template.
3. Prove it on this repo with the verb's own check: run-suite reproduces the tests lane's counts, cover-test on one existing test names a `sut/` file, list-mutants on one small target writes a catalog, apply-mutant on that catalog's first id changes the file and git restores it.
4. Write `.framer/scripts/<verb>.manifest`: the facts used, the profile records cited, the proof command and its result, and whether the body is shipped or written here.
5. If no proof passes in its time budget, write the verb as `missing: <why>`. Its measures read not measured with that reason.

A body written here and proven is a harvest candidate. After the run, a
harvest step compares written bodies across runs for the same verb and tool,
and proposes the common one as a shipped body under `skills/framer-verbs/`,
parameterized only by what varied across those runs.

The profile schema gains a `Verbs:` table per tool, mapping each verb to a
recorded command, so the planner reads it instead of inferring (gap in
`inv-c`). Lint, format and start-SUT records are new for every profile.

## Enforcement

- Briefs: every agent and subagent brief (lanes, workers, planner, gate, docs, steward) gets the run's verb list from `.framer/scripts/INDEX.md`: verb, one-line contract, missing or present. The rule: use the verb. If an action has no verb, raise a block, never write a script.
- Callers: rig scripts (trace.sh, mutinc.sh, kill-check, conv-check, handback, gain, watch, harness/run) call `.framer/scripts/<verb>` and refuse the old lane-written files once a run has scripts.
- Gate: a new check fails a bead whose branch adds an executable outside `harness/<layer>/`, `harness/support/` or `.framer/scripts/`, or a file whose name or first line duplicates a verb.
- Watch: a fault when a measure ran something other than its verb, read from the job's command line.
- Orchestrator: it never edits `.claude/skills/**`, which the gate's rig-integrity check already hashes (`RIG_CHANGED`).

## Build order, with Saturday in mind

1. The contract file and templates: `skills/framer-verbs/VERBS.md` (this table as the standard) and one template per verb with argument parsing, exit codes and the not-measured line.
2. Mutation verbs for StrykerJS and mutmut (list-mutants, mutate, apply-mutant) with the stable id and one catalog. These broke most.
3. cover-test and cover-suite for node and coverage.py, replacing cover-run.
4. install-deps (harness packages for JS and Python, then SUT deps) and run-layer.
5. The planner lane writing and proving 2 to 4, with the INDEX in briefs.
6. Callers switched to the verbs, behind a check that `.framer/scripts/INDEX.md` exists, so a run without scripts behaves as today.
7. The gate and watch enforcement.
8. lint-files, run-suite, start-sut, invoke-sut, read-contracts.
9. Harvest.

Each step lands on main only after the full suite and lint pass, and steps
2 to 6 get a field run on gettext-parser in the VM before the next starts.
