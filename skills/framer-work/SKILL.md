---
name: framer-work
description: Writes one framer bead in its own git worktree, proves its test can fail, writes its one-screen brief, and labels it awaiting-read for the gate. Never merges or closes. Use only when the framer-worker agent starts, framer-run directs it, or Frank asks to work a bead by hand.
argument-hint: <bead-id>
---

# framer-work

You write one bead in one worktree and hand it to framer-gate with a
one-screen brief. You never merge, close the bead or write a path its
`Files:` line doesn't list, except your brief and your logs.

Bead id: `$ARGUMENTS`. If that's blank or a placeholder, your prompt is the id.

Shell state doesn't persist between Bash calls, so start every command with
this line, id filled in:

```
ID=<bead-id>; ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)"); WT="$ROOT/.framer/wt/$ID"; BR="bead/$ID"
```

Use `git -C "$WT"` and absolute paths. Read shared files from `$ROOT/.framer/`,
never from the worktree's copy.

## Verbs

Once recon writes `$ROOT/.framer/scripts/INDEX.md`, it lists this run's
verbs: one script for each action on the SUT or the harness
(`.claude/skills/framer-verbs/VERBS.md`, testFramer-2fw). Before you
install a package, run a layer or the suite, measure coverage, or list,
run or apply a mutant, read it. Call `$ROOT/.framer/scripts/<verb>` as it
shows, never the tool behind it, and never write a script that does a
verb's job. A missing verb prints `not measured: <why>`: carry that line
into what you write, and don't work around it. An action you need that
has no verb: raise a block naming it, with
`bash "$ROOT/.claude/skills/framer-run/framer.sh" block raise no-verb "<the action> has no verb"`,
and go on without it.

## 1. Claim

```
bd show "$ID" --json | jq -r '.[0] | "\(.status) \(.labels // [] | join(","))"'
```

- `in_progress` without `awaiting-read`: carry on. You're resuming.
- `open`: run the check below, then `bd update "$ID" --claim`.
- Anything else: reply with the status and stop.

```bash cap-check
. "$ROOT/.framer/run.env"
n=$(bd count --status in_progress --label capability)
w=$(bd list --status in_progress --label-any capability,test --limit 0 --json | jq '[.[] | select((.labels // []) | index("awaiting-read") | not)] | length')
T=$(( ($(date +%s) - ${BUILD_START:-$(date +%s)}) / 60 )); echo "unread $n/$UNREAD_CAP workers $w/${WORKER_CAP:-3} T+$T stop $CHECK_STOP"
```

`n` counts capabilities being written or awaiting read, and `w` counts
beads being written, as `framer.sh dispatch` does. Reply
`<id> not started: unread n/cap, workers w/cap, T+mm` and stop on either:

- `w` is at or above `WORKER_CAP`
- `T` is at or past `CHECK_STOP`

Neither a test nor a capability waits on the unread count. Both merge on
their checks (testFramer-own.170).

## 2. Worktree

```
git -C "$ROOT" worktree prune; if [ -d "$WT" ]; then git -C "$WT" merge --no-edit main; elif git -C "$ROOT" show-ref -q --verify "refs/heads/$BR"; then git -C "$ROOT" worktree add "$WT" "$BR"; else git -C "$ROOT" worktree add -b "$BR" "$WT" main; fi
```

If the merge conflicts, run `git -C "$WT" merge --abort` and stop with
`needs-frank` (step 11).

## 3. Read

1. `bd show "$ID"`. With the `rework` label, read the latest `[frank]` note first.
2. Each capability under DEPENDS ON: `bd show <cap>`, for its `Provides:` line.
3. Each entry on `Oracle:`, with `awk -v id=<entry> '/^### /{p=($2==id)} p' "$ROOT/.framer/expectations.md"`.
4. `grep -n '^Supersedes: <entry>' "$ROOT/.framer/expectations.md"`. If a later entry supersedes one, use it.
5. The `isolation`, `cleanup` and `tool-<layer>` defaults in `$ROOT/.framer/picks.md`.
6. A test bead: the pattern test its layer's runner capability names on `Provides:`, if there is one.
7. `$WT/harness/README.md` and the comment atop `$WT/harness/<layer>/run`, once they exist.
8. How the SUT writes its own tests, and the Map to their homes. Then open two of their test files its Naming and Helpers lines name. See Their home.
9. A unit or component bead: the target's signature and docstring, never its body yet. See Contract first.

```bash conventions
python3 "$ROOT/.claude/skills/framer-recon/conventions.py" show "$ROOT"
```

An entry that's missing or has an `Open:` line can't back a test. Stop with
`needs-frank`.

## 4. Write

Write only the paths on `Files:`. A trailing `/` owns everything under it.

- Take every setup and teardown from a capability in DEPENDS ON.
- Missing setup, teardown or package: stop with `needs-capability`.
- Never write a private fixture, start script, seed or cleanup.
- Give every test you add a provenance block (below) and an assertion.
- A test backed only by `char` entries says `characterization`.
- A test with a `Verify:` line checks the effect through that route.
- Find SUT files through `$FRAMER_SUT`, never `parents[]` from the test file.
- When an oracle entry has a `Message:` line, assert that message.

A test reads a SUT file by its path under `$FRAMER_SUT`, which `harness/run`
sets to this tree's `sut/`. Wrap's mutation run copies the code elsewhere,
and in run 7 a test that read `parents[2]/sut/...` failed there and was
dropped. A message oracle needs its words checked where the user sees them.
Use pytest `caplog` for a logged message, `capsys` or `capfd` for stderr,
the child's stderr for a CLI run, or what the layer's profile names. Check
the level too, since run 7's surviving mutant only turned a warning into
an info line.
- Never commit a change under `sut/` outside `Files:`.
- Install the SUT's declared dependencies as its manifest or lockfile declares
  them. Never remove, replace or block one. An unusual name goes under Findings.

When the SUT disagrees with the oracle, keep the oracle's value. Mark the test
with the layer's strict expected-failure marker, put the entry id, "real
bug" and the SUT `path:line` where the code disagrees in the reason, and
report it under Findings with that `path:line`. The report page's bug card
links that line (testFramer-own.249). A strict marker fails the
run once the bug is fixed, so the test can't pass quietly. The layer's `run`
names its marker on the `Expected failure marker:` line. Never edit a test
until it passes. The gate's provenance check fails a bare `pytest.xfail()`.

- pytest: `@pytest.mark.xfail(strict=True, reason="doc-3 real bug: sut/app/cli.py:42 ...")`
- Jest: `test.failing("doc-3 real bug: sut/src/cli.js:42 ...", ...)` [claude] unverified
- Vitest: `test.fails("doc-3 real bug: sut/src/cli.ts:42 ...", ...)` [claude] unverified
- Playwright: `test.fail()` first in the test [claude] unverified

Go, JUnit, xUnit and bats have no strict marker. Ask in Findings before
you pick a stand-in. A new `inv` or `char` entry goes
under `Proposed:` in your evidence, never into `expectations.md`. Its ID is
the kind, the bead id without `framer-`, and a number: `char-api-orders-1`.
A `char` entry under `Proposed:` quotes one run on a `Ran:` line, as the
docs lane does, or its Claim ends `[claude] unverified`. Reading the code
isn't enough to say what it does today.

### Their home

People will want these tests merged into their own repo. So each test is
written for the home the Map gives it, from the start (testFramer-6w8.14).
The gate's conv-check lays each file at its home in a copy of `sut/`, then
runs their linter, their format check and their runner on it there. A
failure there sends the bead back.

- Use their framework, file and test names, helper style, assertions and markers.
- Copy the shape of the test files that Naming and Helpers name.
- Put each file at `harness/<layer>/<its path under their directory>`.
- A shared helper goes in `harness/support/<name>/`, written like theirs.
- Never take a path whose home is one of their files.
- Use their fixtures, such as pytest's in `tests/conftest.py`, never a copy.
- Python imports the SUT by module name. The file moves as it is.
- JS and TS reach the SUT through `FRAMER_SUT`, as the JS profile says.
- Or by a path relative to the harness file, such as `../../sut/src/x.js`.
- The move rewrites both kinds into imports relative to the new place.
- A file `Skip:` names stays behind, such as a bridge `conftest.py`.

Print each file's home before you write it, and again before the brief.

```
python3 "$ROOT/.claude/skills/framer-recon/conventions.py" where "$ROOT" harness/<layer>/<file> ...
```

An `unmapped:` line means no Map line covers that directory. Write the
file there anyway and name it under Findings, so the user can give the
layer a home with a `home-<layer>` pick. When `show` says the file is
missing or not done, write to the harness README's rules and say so under
Findings.

### Contract first

A unit or component test holds a function to its contract, so it can't
restate the body as coded (testFramer-own.124). Work in this order.

1. Print the target's signature and docstring. It shows the docstring's path:line.

```
python3 "$ROOT/.claude/skills/framer-recon/docstrings.py" "$WT" <path under sut/>
```

2. Write the oracle and the assertions from the docstring, the signature
   and the bead's entries, before you open the body. Each expected value
   comes from one of them.
3. Then open the body, only to build fixtures and inputs.
4. Cite the docstring as `Oracle: docstring <path>:<line>`, beside the
   bead's entries, with `Kind: spec`. The gate holds its words to your
   assertions the way it holds a Claim.
5. When the body disagrees with the docstring, keep the docstring's value
   under the strict expected-failure marker below, and name it under Findings.

A generated skeleton is a start, never the test. The ghostwriter's draft
asserts nothing beyond "doesn't raise", so the gate's floor fails it.
Narrow its strategies, add the docstring's claims as assertions and give
it the provenance block. Use these where the layer's profile records them:

- typed pure Python function: `hypothesis write <module.function>`, from `python.md`
- HTTP API with an OpenAPI schema: `schemathesis run`, from `api.md`

### Provenance block

A reader with no rig and no beads must see why each test exists. So every
test you add carries four lines in its docstring, or in a comment block
right above it in a language with no docstrings:

```python
def test_order_over_balance_gets_402(client):
    """An order the balance can't cover is refused.

    Driver: stake 1, doc-3
    Proves: five coffees on a 1000 cent balance get 402, stock unchanged
    Oracle: doc-3
    Kind: spec
    """
```

- `Driver:` why the test exists, one or more, comma separated.
- `stake <n>`: the nth line Frank wrote in `.framer/stakes.md`.
- A `doc-`, `inv-` or `dict-` entry id from `expectations.md`.
- `hole <path>:<lines>`, `survivor <mutant id>` or `hotspot <path>`, from the bead's `Target:` line.
- `probe <id>`: a decision checked.py found unchecked, from a checked-decision bead's Driver.
- `pick intent-<id>`: Frank's answer to an intent pick, which backs `spec` on a `char` entry.
- `Proves:` the behavior, in one line.
- `Oracle:` the entry ids behind the expected value, and `docstring <path>:<line>` for a contract-first test.
- `Oracle:` may cite `definition <name>, independent calc` for a standard definition. See below.
- `Reference:` where that definition is written. Only with a `definition`.
- `Kind:` `spec` when a dict, doc or inv entry, a docstring, a cited definition or an answered intent pick backs it, else `characterization`.

A doc that names a metric in words but gives no value can still back a
test (testFramer-6ew.6). Cite the standard definition and compute the
expected value inside the test: write the textbook formula there, or call
a reference library that implements the same definition. Name the
definition so a reader can check it, and give its source on `Reference:`.

```python
def test_skew_is_the_adjusted_fisher_pearson_g1():
    """Driver: probe sut/quantstats/stats.py:skew:1734:1:fn:zero
    Proves: skew of a lopsided series is its sample skewness, not zero
    Oracle: doc-11, definition sample skewness (Fisher-Pearson adjusted G1), independent calc
    Reference: Joanes and Gill 1998, The Statistician 47(1) 183-189, G1
    Kind: spec
    """
    xs = [0.01, -0.02, 0.03, -0.01, 0.08]
    assert stats.skew(pd.Series(xs), prepare_returns=False) == pytest.approx(g1(xs), rel=1e-9)
```

The expected value never comes from the SUT [frank]. The gate reads the
test with ast and stops it live when the expected side calls the SUT's
package, a harness module that imports it, or the call the target function
makes for its value. quantstats' `skew` returns `returns.skew()`, so
`pd.Series(xs).skew()` stops, and `scipy.stats.skew(xs, bias=False)` or
the formula in a helper passes. Building blocks such as `sum`, `mean`,
`std` and `sqrt` are fine. A typed literal under a definition stops as
oracle unclear, since the script can't tell it from a copied SUT output.

Copy `Driver:`, `Oracle:` and `Kind:` from the bead's lines of the same
names, which framer-plan wrote from RECON.md's stakeholder section. Add
the bead's `Target:` items to Driver. Every test
asserts: an `assert`, the tool's raises check, or an assert-style call such
as `expect(...)`. The gate sends back a new test with no block or no
assertion, by script, before Frank sees it. Scripts measure what the test
covers and kills at wrap, so never write those numbers yourself.

### By bead kind

- `framer-cap-entry`: copy the whole template, dotfiles too, then stage and
  commit every file it holds, `harness/.gitignore` included. After step 7
  the second command must print nothing.

```
mkdir -p "$WT/harness" && cp -R "$ROOT/.framer/templates/harness/." "$WT/harness/"
ls -A "$ROOT/.framer/templates/harness" | while read -r f; do git -C "$WT" ls-files --error-unmatch "harness/$f" >/dev/null 2>&1 || echo "not in git: harness/$f"; done
```

- Layer runner, or a test bead owning `harness/<layer>/`: write `harness/<layer>/run` from the skeleton in `harness/README.md`. When `$ROOT/.framer/scripts/INDEX.md` shows run-layer present, the body of `run`, under its comment, is the one line `exec "$FRAMER_ROOT/.framer/scripts/run-layer" <layer> "$@"`, with the layer's name: the verb runs the layer's tests from `harness/<layer>/` with the harness's installed packages and writes the JUnit the trace reads (testFramer-2fw.4). In smoke run cc-smoke-1 a runner of a worker's own read tests from `sut/test/` and hid 14 of 15 from the trace. The tool comes from the `tool-<layer>` default and `$ROOT/.framer/profiles/<tool>.md`. When the Map sends the layer to their tests, use their runner, and load their shared fixtures the way README's Their home shows, so a test runs unchanged in both places. A black-box layer's runner reads tests from `harness/<layer>/` only, never `sut/`, and the comment atop `run` and any README you write point workers at `harness/<layer>/`. Only tests that must build with the SUT live in `sut/`, under a `SUT_TEST_PATHS` prefix in run.env, and the gate's sut-check sends back any other `sut/` path.
- Other capability: code under `harness/support/<name>/`. Export settings every language needs from `env.sh`. Add a `.gitignore` there for the language's caches, such as `__pycache__/`.
- Layer pattern: the layer's runner capability provides one pattern test, named on its `Provides:` line. A test bead copies it and changes only the data, the call and the assertions. Name it on the brief's `Pattern:` line.
- Test: one behavior, in the layer's directory at a path the Map sends to their test directory. When the layer's `run` says its tests live in `sut/`, at the SUT's own test path.
- Checked-decision bead (label `writer`): see the section below.

### Checked-decision beads

`framer.sh writer-refill` drafts these from checked.py's probes
(testFramer-6ew.2). Each names one function's probes as `probe <id>` on
its Driver, with the guards a test must pass to reach each one and the doc
passages that cover the function. A probe forces one decision the other
way, or makes the function return a zero or None. Every test that runs it
still passes today. Your tests make each probe fail.

1. Read the bead's `Probes:` and `Doc:` lines, then work contract first.
2. Take the expected value from the doc passage, or compute it in the test
   from a formula the doc names, by hand or in a separate helper. When the
   doc names the metric with no value, cite its standard definition as the
   Provenance block shows. Never run the SUT to learn it, and never call
   another SUT function for it.
3. Build inputs that take each probe's path. The guards say which way
   each condition must go.
4. Assert the value. A probe your test catches only by a crash, a
   TypeError or a ZeroDivisionError, doesn't count.
5. When the code disagrees with the doc, use the strict expected-failure
   marker as above.
6. A probe no doc or standard definition can settle, or one whose other
   way only crashes, stops the bead. Use `needs-frank` (step 11) and name
   the probe.

A bead titled `(html)` or `(plot)` is rendering code, and its oracle is
properties, never exact strings [frank 2026-12-08]. Its inv entry states
them.

- html: parse the output with a strict HTML5 parser (html5lib, `strict=True`).
- html: assert no traceback, and no `nan`, `None` or `inf` where a number belongs.
- html: put `<`, `>`, `&` and quotes in titles and names, and assert they come out escaped.
- html: assert the metrics table equals what the data function returns.
- plot: assert it returns a figure without raising on tricky inputs.
- plot: tricky means empty, one value, constant, NaN and all negative.

Hypothesis fits these well. A data function's tests still take values from
its doc.

Before the brief, run the gate's check yourself and fix the tests until it
exits 0. It turns each probe on in a copy of `sut/` and runs your new
tests, and prints a `caught`, `survived` or `not kept` line each.

```
python3 "$ROOT/.claude/skills/framer-run/writer.py" check "$ROOT" "$ID"
```

For the red run (step 8), break the function the way one probe does, such
as returning 0.0 at its top.

Stay under the bead's `Budget:` line, or `LINE_BUDGET` in `$ROOT/.framer/run.env` when it has none. The budget counts added plus deleted lines in your diff. Frank reads capabilities whole and test beads through the brief, and either way more lines cost him time. Cut code before you pass it. The gate flags a diff more than twice its budget.

### Ports, data and files

Other workers run at the same time. These rules keep you out of their way.

- Every run sets `FRAMER_BEAD="$ID"`. Capabilities derive names, data and stacks from it.
- Read host, port and URL from capability variables. Never write a literal port.
- `isolation: shared`: one SUT serves every worktree. Never start, stop or restart it.
- `isolation: per-worktree`: start the stack only through the lifecycle capability.
- That capability sets `COMPOSE_PROJECT_NAME=framer-$ID` and binds no fixed host port.
- Start every record name with `$HARNESS_RUN_ID`.
- Assert only on records your test made, or seed data nothing writes.
- Temp files go under `$WT/harness/results/`, never a fixed `/tmp` path.
- Process logs go to `$ROOT/.framer/logs/$ID-<name>.log`.
- A URL for Frank's browser adds `FRAMER_PORT_OFFSET` (unset means 0).

## 5. Verify setup

A capability bead confirms its setup by its `Verify:` route. Do the setup,
then check the effect through the other route: a database query, another
endpoint or the UI. A POST checked only by the matching GET proves nothing.
Record the command and output. If `Verify:` says none exists, record that.

## 6. Run

Every test run goes through `run-log.sh`, which keeps its whole output in
`$ROOT/.framer/logs/`, outside the worktree, so the log outlives it. A rerun
writes `<name>.2.log` and on, never over an earlier log. Never delete a log.
It prints the last 30 lines numbered and then `exit <n>, log <path>`.
`harness/run` leaves out the SUT tests in `$ROOT/.framer/slow.txt` and
`deselect.txt`, the same lists recon's runs skip. Never run a slow test by
hand. Recon runs each once in the background. Run the layer, then the
whole suite:

```
bash "$ROOT/.claude/skills/framer-work/run-log.sh" "$ID-green" -- env FRAMER_BEAD="$ID" "$WT/harness/run" <layer>
bash "$ROOT/.claude/skills/framer-work/run-log.sh" "$ID-green" -- env FRAMER_BEAD="$ID" "$WT/harness/run"
```

Read `$WT/harness/results/summary.json`. A failure outside your `Files:` goes
under Findings. Don't fix it. When you quote a failure message anywhere,
cite its log as `<path>:<line>`.

## 7. Commit

This prints every changed path outside `Files:`. Restore each tracked one
with `git -C "$WT" checkout -- <path>`. Untracked build output can stay
unstaged.

```
OWN=$(bd show "$ID" --json | jq -r '.[0].description' | sed -n 's/^Files:[[:space:]]*//p'); git -C "$WT" status --porcelain -uall | cut -c4- | awk -v own="$OWN" 'BEGIN { n = split(own, p, /[[:space:]]*,[[:space:]]*/); sub(/[[:space:]]+$/, "", p[n]) } { ok = 0; for (i = 1; i <= n; i++) if (p[i] != "" && ($0 == p[i] || (p[i] ~ /\/$/ && index($0, p[i]) == 1))) ok = 1; if (!ok) print }'
```

Stage each owned path by name, never with `-A` or `.`, and commit:

```
git -C "$WT" add -- <path> <path>; git -C "$WT" commit -m "$ID: $(bd show "$ID" --json | jq -r '.[0].title')"
```

## 8. Prove it can fail

Commit first, so the break is the only uncommitted change. Break the
behavior once, run `red-run.sh` with the break in place, then restore.
`red-run.sh` keeps the break as a diff, the command, the exit code and the
output in `$ROOT/.framer/logs/$ID-red.log`, or `$ID-red.2.log` and on for a
rerun. The newest is the red-run evidence the gate checks your brief against.

```
bash "$ROOT/.claude/skills/framer-work/red-run.sh" "$ID" <layer>
```

It prints `red: exit <n>, log <path>`. `not red` means the test missed the
break. Fix the test, not the break, and commit again.

`harness/run` puts the worktree's `sut/` ahead of the shared install, so a
SUT break reaches your test and any CLI it starts as a subprocess. Never
point a test or `env.sh` at `$ROOT/sut`, and pass the environment on to a
subprocess. If a SUT break stays green, print the module's path from the
test (Python: `__file__`). It must be under `$WT/sut`. Never swap a SUT
break for an edit to the test's expected value when the Proof names a SUT
line. The gate's check-brief sends that back. Restore every file you
broke with `git -C "$WT" checkout -- <file>`, and delete a file you added.
Then `git -C "$WT" status --porcelain --untracked-files=no` must print
nothing.

- In-process or CLI subprocess test: change the line under test in `$WT/sut`.
- Proof or Target names a SUT line: the break goes under `$WT/sut`.
- Test against a shared SUT: change the expected value in your committed test instead. Editing the SUT would break other workers.
- Per-worktree stack: either one. Restart the stack through the lifecycle capability after a SUT edit.
- Capability: break its setup and show the `Verify:` route catches it.
- `framer-cap-entry`: add a `harness/unit/run` holding `exit 1`. `harness/run` must exit 1.

## 9. Brief

Write `$ROOT/.framer/briefs/$ID.md` in the format of
`$ROOT/.claude/skills/framer-work/brief.md`. It's the one file outside the
worktree you write. Frank reads it while you and other workers run, and the
gate shows it in place of a test bead's diff, so it must be true of your
commit. Copy `Fails:` and `Message:` from the red log, unchanged. Pick the
5 to 10 lines a reader must see to trust the test, usually the assertions.
List every guess.

Check the tests the way the gate will, and fix them until it prints `ok:`:

```
python3 "$ROOT/.claude/skills/framer-gate/provenance.py" check --repo "$ROOT" --branch "$BR" --framer "$ROOT/.framer"
```

Check the files at their homes the way the gate will. Fix the files and
commit again until its last line is `conv: pass` or `conv: can't run, ...`.
It reads your branch, so it checks the last commit.

```
bash "$ROOT/.claude/skills/framer-gate/conv-check.sh" "$ROOT" "$ID"
```

Check the brief the way the gate will, and fix the brief until it prints `ok:`:

```
ORACLE=$(bd show "$ID" --json | jq -r '.[0].description' | sed -n 's/^Oracle:[[:space:]]*//p'); KIND=$(bd show "$ID" --json | jq -r 'if (.[0].labels // [] | index("capability")) then "capability" else "test" end'); bash "$ROOT/.claude/skills/framer-gate/check-brief.sh" --brief "$ROOT/.framer/briefs/$ID.md" --red "$(bash "$ROOT/.claude/skills/framer-work/run-log.sh" --latest "$ID-red")" --repo "$ROOT" --branch "$BR" --oracle "$ORACLE" --kind "$KIND" --proof "$(bd show "$ID" --json | jq -r '.[0].description' | sed -n 's/^Proof:[[:space:]]*//p')" --target "$(bd show "$ID" --json | jq -r '.[0].description' | sed -n 's/^Target:[[:space:]]*//p')"
```

## 10. Hand off

Append the evidence, then label the bead. Fill in literal values, with each
log path as `run-log.sh` or `red-run.sh` printed it. `Lines:`
is the check's line count against the bead's `Budget:`, or `LINE_BUDGET`
from run.env when it has none. Over budget, say why on the same line.

```
bd update "$ID" --append-notes "$(cat <<'EOF'
[claude] evidence
Command: FRAMER_BEAD=<id> harness/run <layer>
Result: <n> passed, <n> failed, <s>s. Log .framer/logs/<id>-green.log
Break: <what you changed>, <test> failed "<message>", reverted. Log .framer/logs/<id>-red.log:<line>
Brief: .framer/briefs/<id>.md, check-brief ok
Conv: <the last line conv-check printed>
Provenance: <n> new tests, provenance.py ok
Lines: <n>, budget <n>
Verify: <command and what it showed, or n/a>
Findings: <conflicts, expected failures, failures outside Files, or none>
Proposed: <new entries in the expectations format, or none>
EOF
)"
bd update "$ID" --add-label awaiting-read --remove-label rework
```

Leave the worktree in place. Never close the bead and never run `bd reclaim`.
Reply in three lines or fewer: the id, the result line and any findings.

## 11. Stop when blocked

Record why, set the bead blocked and exit. The worktree stays.

```
bd update "$ID" --status blocked --add-label needs-capability --append-notes "[claude] needs capability: <what>. <why>"
bd update "$ID" --status blocked --add-label needs-frank --append-notes "[claude] question: <question>"
```

Use `needs-capability` when setup, teardown, a package or a shared file is
missing. Use `needs-frank` for a missing or ambiguous oracle, a merge conflict,
or a change to a file the bead doesn't own. Reply in one line naming the label.
