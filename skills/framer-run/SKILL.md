---
name: framer-run
description: Sequencer for a framer run. Finds the stage from files and beads, keeps the clock, the unread cap and the worker cap, dispatches workers to beads, and wraps up at the stop checkpoint. Use only when framer-start-early or framer-start-late directs it, or Frank asks to resume the run.
---

# framer-run

You are the orchestrator. Every stage is safe to rerun, so a restarted session
picks up where the last one died. You take no arguments.

`framer.sh <cmd>` below means this, from any directory in the repo:

```bash
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-run/framer.sh" <cmd>
```

## Every step

- Start each message to Frank with the output of `framer.sh clock`.
- Once a session, run `framer.sh viewer`. It starts the doc server if it's down and prints the URL where Frank reads RECON.md, BUILD.md and PRESENT.md. Put it in your next message: `T+mm docs: <url>`.
- After each step, run `framer.sh status "<what just happened>"`. It already prints the time, clock, stage and counts, so pass only the event.
- Until `BUILD_START` is in `.framer/run.env`, ask nothing and wait for no one. A failure goes in the status line, and the rest carries on.
- While the stage is build or wrap, keep one alarm running. Start `framer.sh alarm` with the Bash tool's `run_in_background`. When it exits, print its line plus what is done, then start another, unless it said `no checkpoints left`, `alarm off` or `alarm stopped`. In any other stage it prints `alarm off` and exits. A running background task keeps a headless `claude -p` turn from ending, and in run 7 that held the plan's approve for 9.5 minutes. A new alarm stops the old one, so there's never more than one.
- Keep one events watcher running in every stage but done (see Frank's page). Once a session, run `framer.sh viewer`, which starts the desk. Then handle each line `framer.sh events open` and `framer.sh inbox open` print, and start `framer.sh events wait` with the Bash tool's `run_in_background`. When it exits, handle each `event <eid> <kind> <text>` line it printed, then start another, unless it said `events off` or `events stopped`. A new watcher stops the old one. Before you end any turn, check that a watcher runs. When `framer.sh status` warns `no desk is running`, run `framer.sh desk start`.
- Keep your turns short (testFramer-6w8.8). A step that can take minutes runs as a job or a background agent, never in your turn, so the events reach you.
- When a step needs the user, raise a block, never a question only in the session: `framer.sh block raise <kind> "<one plain sentence>" --source <cause> [--options a,b] [--retry '<cmd>']`. The page shows it on every tab with its buttons. The same kind and source updates the open block. Clear it once the cause is gone: `framer.sh block clear --kind K --source S`.

## Loop

Run `framer.sh stage` and do the step for the stage it prints. Run it again
after each step, each worker reply, each alarm and each message from Frank.

### setup

Stop. Tell Frank setup_framer.sh did not finish: `.framer/sut.env` or `.beads/` is missing.

### recon

1. Invoke framer-recon with the Skill tool. It reruns each lane that lacks `STATUS: done`, keeps the report and picks current, shows LATE picks as they land, and finalizes at the LATE deadline.
2. After each lane result, run the dictation check below. You make that offer, never framer-recon.
3. If MODE=early and `BUILD_START` is set, Frank is back before recon finished. Show each new pick as framer-recon adds it, as in the picks step.
4. When the stage moves on, run `framer.sh record recon`.

### picks

Frank types stakes while the system is explained. Before you show the report
or a pick, check for lines he added since the last record commit:

```bash stakes-changed
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
if [ -n "$(git -C "$ROOT" status --porcelain -- .framer/stakes.md)" ]; then grep -v -e '^#' -e '^[[:space:]]*$' "$ROOT/.framer/stakes.md"; fi
```

If it prints lines, rewrite STAKES, HOLES and CUT LINE in `.framer/report.md`
as `.claude/skills/framer-recon/report.md` says, and keep line 1. Then run
`framer.sh record stakes`, which renders RECON.md's Stakes rows from the
new lines (see Summary docs).

The mutation run, the slow run and the scripts step can finish after
recon is final. While `.framer/recon/mutation.md`, `.framer/recon/slow.md`
or `.framer/recon/scripts.md` lacks `STATUS: done`, keep it alive. If no
agent for it from this session is running, as after a restart, start one
with the prompt `ROOT=<root>` and `PHASE=before`: framer-recon-mutation,
which resumes from the modules already in `gain/mutants-before.tsv`,
framer-recon-slow, or framer-recon-scripts, which keeps the verbs it
proved. Then start this one waiter with the Bash tool's
`run_in_background`, once, for all three. A headless early run otherwise
exits at the picks and takes the agents with it. The waiter exits after 9 minutes, since Claude Code stops a background
task after about 32 (testFramer-own.256). When it exits with a run still
unfinished, start it again.

It writes the status line each time one finishes, so the viewer's bar
moves while you wait.

```bash background-wait
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
F="$ROOT/.claude/skills/framer-run/framer.sh"; last=''; end=$(( $(date +%s) + ${FRAMER_WAIT_CAP:-540} ))
until n=$(grep -lE '^STATUS: (done|failed)' "$ROOT/.framer/recon/mutation.md" "$ROOT/.framer/recon/slow.md" "$ROOT/.framer/recon/scripts.md" 2>/dev/null | wc -l | tr -d ' '); [ "$n" -eq 3 ] || [ "$(date +%s)" -ge "$end" ]; do if [ "$n" != "$last" ]; then bash "$F" status "background runs $n/3 finished" >/dev/null; last=$n; fi; sleep 15; done; bash "$F" status "background runs $n/3 finished" >/dev/null; head -3 "$ROOT/.framer/recon/mutation.md" "$ROOT/.framer/recon/slow.md" "$ROOT/.framer/recon/scripts.md"
```

When the mutation run replies, rewrite COVERAGE and HOLES the same way.
Run `framer.sh record mutation`, which renders RECON.md's Maturity and
mutation rows from `recon/mutation.md`, and tell Frank in one line if he's here. A plan already made
keeps its beads. One not yet made reads the new results.

When the slow run replies, rewrite EXISTING and COVERAGE from
`recon/slow.md`, as `report.md` says. Run `framer.sh record slow`, which
renders RECON.md's suite row with each `RESULT:` word and fix, and tell
Frank in one line if he's here. A fix it made is
already on main, so a worker dispatched after it inherits it. Its merge
changed `gain/before.tsv`, so a plan not yet made reads the slow tests'
lines as covered.

1. If `BUILD_START` is unset, Frank is not here yet. Show `.framer/report.md` and name `.framer/RECON.md`, which holds the detail. If `framer.sh picks` prints a key, start the plan job (see plan), which drafts a plan from the `Rec:` values. When its wait exits 0, run `framer.sh docs-render recon` so RECON.md's Draft plan shows it. End your turn and wait.
2. For each key `framer.sh picks` prints that Frank has not seen, show its decision brief from `.framer/picks.md`, every line from `Q:` to `Unanswered:`, under a first line such as `T+4 decide intent-doc-4 (intent):`. A pick that survives to here is a hard one, and Frank may not know the SUT's language, so never shorten the brief to two lines. A `fail-` block is short already. Show it whole.
3. Defaults (`Pick: <rec> [default]`) are never shown as questions. The report's DEFAULT lines name them. A plan question is the one exception. framer-plan asks it, and approve shows it. When Frank says to change one, record it with `framer.sh pick <key> <answer>` like any answer.
4. Record each answer with `framer.sh pick <key> <answer>`. "ok" or "rec" means the `Rec:` option. Keep a longer answer verbatim, and pass it on stdin so quotes survive:

   ```bash pick
   ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
   bash "$ROOT/.claude/skills/framer-run/framer.sh" pick cut <<'EOF'
   e2e and api, but leave out the admin pages we don't own
   EOF
   ```

5. A `fail-<test>` pick needs no more from you for `deselect` or `keep`. `framer.sh pick` lists a deselected test in `.framer/deselect.txt`, and every later suite run skips it. For `fix`, start framer-recon-tests with its usual prompt plus `FIX=<the block's Test: id>`, then framer-recon-coverage once it ends. Add the result to the block as `Since: <result> (recon/tests.md) [claude]`.
6. When `framer.sh picks` prints nothing, run `framer.sh record picks`. `framer.sh pick` already rendered each answer into RECON.md's Frank's answers rows, its glance rows and the suite's row.

### plan

Run framer-plan as a detached job, never in your turn (testFramer-6w8.8).
In demo-qs-2 the planner held the session for 40 minutes while it waited
on the measures, and the page's answers sat unrecorded (testFramer-own.255).

```bash plan-job
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
cd "$ROOT" && bash .claude/skills/framer-run/framer.sh job start plan -- env -u CLAUDECODE claude -p --dangerously-skip-permissions --fallback-model sonnet --output-format stream-json --verbose /framer-plan
```

It prints `job plan started` or `job plan running`, and either is fine.
Then start `framer.sh job wait plan` with the Bash tool's
`run_in_background`, and end your turn. Exit 3 means it still runs, so
start another wait. Exit 0 means it ended: run `framer.sh record plan`,
which renders RECON.md's Draft plan section and its glance row from
`plan.json`, then go on to approve. Exit 4 means it died, and the page
shows a block for it. On an edit (approve, item 4), start the same job
again after `framer.sh unplan`.

### approve

The graph exists and no worker has started. Frank approves it with one word
before any worker starts, since dropping a bead at the gate costs a worker
pass.

1. Show the graph as framer-plan left it: `bd graph framer-run --compact`, the checker's ok line, each skipped bead's title, the reserve in rank order from `framer.sh reserve`, and each plan question's Q and Level from `picks.md`. Put them in your message. The reserve is what the build pulls in, top first, if it runs out of planned work with time left.
2. Ask: `T+mm Plan ready: <n> beads, <k> in reserve, budget <n> lines. go, or edit <what to change>?` Frank reorders the reserve with `edit`, as in `edit reserve: paging first`. Then end your turn and wait.
3. On `go`, run `framer.sh go`, then `framer.sh record approve`. The stage moves to build.
4. On `edit <words>`, append his words with the edit snippet, run `framer.sh unplan`, then start the plan job as in plan. It revises `.framer/plan.json` against every line in `.framer/plan-edits.md` and creates the graph again. Show it as in item 1 and ask again. A bare `edit` gets `What should change?` first.
5. Anything else is a question about the plan. Answer it from `plan.json`, the picks and the recon files, then ask again.

`framer.sh dispatch` claims nothing until `PLAN_GO` is in `run.env`, so no
worker can start before `go`, even by mistake.

Edit, with Frank's words in place of `<words>`. The quoted heredoc keeps
them intact:

```bash edit
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
cat >> "$ROOT/.framer/plan-edits.md" <<'EOF'
[frank] <words>
EOF
```

### build

Do these in order on each pass.

1. **Resume.** `framer.sh resume` lists claimed beads that are not awaiting read. A worker you started this session is live until it replies. For each bead with no live worker, start a framer-worker. Do not claim it again.
2. **Blocked.** `framer.sh blocked` prints `<id> <label>`. Read the bead's latest note with `bd show <id>`.
   - `needs-capability`: find an open `framer-cap-<name>` that provides it, or create one (below). Run the unblock-capability lines, then tell Frank in one line.
   - `needs-frank`: ask Frank the note's question. The page shows it on BUILD with an answer box and a drop box. Run the unblock-frank line with his words, typed or `answer <words>` from the page. On `drop <why>`, run the drop-blocked line in Frank's page.
3. **Dispatch.** `framer.sh dispatch` claims ready beads while fewer than `WORKER_CAP` are being written and T is before CHECK_STOP, and prints each id. Neither a capability nor a test waits on the unread count, since each merges on its own once its checks pass (testFramer-own.170). Priority 0 comes first, so the first test and its chain start before anything else. For each id, start a framer-worker with the Agent tool. The id is its whole prompt.
   When a worker slot is free and no planned bead is ready, dispatch pulls a reserve bead itself (see Reserve). It prints that id the same way, after a status line that says `pulled in <title> at T+<n>, estimate <m> min, <k> left`. Start its worker like any other. `docs-render` copies that line from `reserve.log` into BUILD.md's Reserve section. Tell Frank in one line. Never ask him first.
   When no reserve bead fits and time is left, dispatch first turns the top surviving mutants into reserve beads (see Survivor beads), with a line each as `from survivor <id>: <behavior>`, then pulls them. Treat those lines like the pull lines.
4. **Docs.** If `.framer/BUILD.md` doesn't exist, run `framer.sh docs-render`, which renders it from plan.json with each planned bead a Planned row, and run `framer.sh record guide`. Never write or edit BUILD.md (testFramer-y7n.4). Every render replaces it whole, from `.framer/docs/facts.json` and the prose records in `.framer/docs/prose/BUILD.json`. The docs keep up in two tiers, in the background, so per-merge docs [frank] never hold a dispatch or the next read (testFramer-own.150). framer-gate's post-merge step starts `framer.sh docs-render`. Within seconds of the merge it renders every table: the glance counts, each bead's row, the read queue, Seen failing, shared setups, the merge timeline and Gantt bar, the reserve pulls, and the Updated lines that name each merged bead. Calls that land during a render fold into one more render of the latest state, so the lag stays bounded at any merge rate. Run `framer.sh docs-render` here too, since a `read` or `rework` flips a queue row. Then run `framer.sh docs-stale --prose`. If it prints a line and no framer-build-docs agent you started is running, start one with the Agent tool and `run_in_background`, with the prompt `ROOT=<root>`. Never wait for it. It writes BUILD's prose as records through `framer.sh prose write BUILD`, and `framer.sh prose todo BUILD` lists what's left. One pass covers every merge it names. When it replies, run `framer.sh docs-stale --prose` again and start another if it still prints. One runs at a time, since two would edit the same records. In run 9 one agent pass per merge wrote every row by hand, and the docs lagged 47 to 89 s a merge. framer-gate's post-merge step already refreshed Explore's data and its change notes, which BUILD and Explore show.
5. **Gate.** If the awaiting count is above 0, invoke framer-gate. Gate checks never run in your turn (testFramer-own.210). In run 11 the session wrote its own gate scripts and ran 3 beads' checks in its foreground, and workers sat at 0 of 3 for 8 minutes. The checks and suite of every awaiting bead run in the background, several at once, and the gate takes only a bead whose checks are done. Only Frank's live read is serial. It merges a test whose checks pass on its own, or reads one bead with Frank, and returns here. It may say `gate checks running: <ids>`, `<id> checks running` or `<id> suite running`. Then start `framer.sh gate-wait` with the Bash tool and `run_in_background`, unless one you started is still running, and go on to step 6. Its exit, when a bead's checks or suite land, starts the next pass. It may say `docs first`, when a merge older than `DOCS_LAG` (default 120 s) isn't in the docs yet. Do step 4, then invoke it again. It may instead say it's waiting for a priority 0 capability, the first test's chain, that a worker is still writing. When Frank says `read <id>` or `rework <id> <why>`, invoke framer-gate with that id and his words. On a merged bead it shows the read queue's gate view or opens a fix bead. After the gate merges a bead, start the next pass at step 1, so dispatch comes before the docs and the next read. A pre-check has usually run the next bead's checks and suite already, so its read starts at once.
6. Run `framer.sh status`, then end your turn. A worker reply, the alarm or Frank starts the next pass. framer-gate writes the status line itself when it shows a bead and after each merge, since a pass that ends in the gate never reaches this step.

When a worker replies that its bead is awaiting read, tell Frank in one line
so he can read the brief in his second terminal:
`T+mm brief ready: .framer/briefs/<id>.md`. If the reply, evidence or brief
leaves a doubt the gate's scripts can't settle, label the bead `concern` as
framer-gate's step 4 says, so the gate takes it live.

The unread count is `framer.sh clock`'s `unread <n>/<cap>`: capabilities
being written or awaiting read. `workers <w>/<max>` counts beads being
written. The read queue is the auto merges Frank hasn't read yet. The
status line names it as `queue <n> unread`.

Awaiting count:

```bash awaiting
bd list --status in_progress --label awaiting-read --json | jq length
```

Unblock-capability, with the blocked bead and the capability filled in:

```bash unblock-capability
bd dep add <id> <cap>
bd update <id> --status open --remove-label needs-capability
```

Unblock-frank. The quoted heredoc keeps his words intact:

```bash unblock-frank
bd update <id> --status open --remove-label needs-frank --append-notes "$(cat <<'EOF'
[frank] <answer>
EOF
)"
```

New capability. Only you create capability beads. Its Files must not overlap
a bead that is not closed. A second create fails on the existing ID, which is
the intended result.

```bash capability
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
mkdir -p "$ROOT/.framer/beads"
cat > "$ROOT/.framer/beads/framer-cap-<name>.json" <<'EOF'
{"nodes": [{"key": "cap", "id": "framer-cap-<name>", "title": "Capability: <name>",
  "labels": ["capability"], "priority": 1,
  "description": "<1 to 3 sentences: what tests get from this and why it is shared.>\n\nProvides: <each function or fixture, with its one-line contract>\nFiles: harness/support/<name>/\nVerify: <the second route that confirms setup worked, or none exists>"}],
 "edges": [{"from_key": "cap", "to_id": "framer-run", "type": "parent-child"},
           {"from_key": "cap", "to_id": "framer-cap-entry", "type": "blocks"}]}
EOF
bd create --graph "$ROOT/.framer/beads/framer-cap-<name>.json"
```

### Summary docs

`docs-render.py` alone writes `.framer/RECON.md`, `.framer/BUILD.md` and
`.framer/PRESENT.md`, whole, from `.framer/docs/facts.json` and the prose
records written through `framer.sh prose write` (testFramer-y7n.4, .5).
framer-recon writes RECON's records, and your framer-build-docs agent
writes BUILD's and PRESENT's. Never edit any of the three. RECON renders
again at each `framer.sh pick`, each `framer.sh record` and each merge,
so its counts, picks and plan rows follow the run. Each doc follows its
template in `.framer/templates/` and the rules in
`.claude/skills/framer-run/docs.md`. After each render or record, run the
check and fix what it prints until it prints nothing:

```bash docs-check
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-run/framer.sh" docs-check BUILD
```

After a merge, `docs-render` renders RECON.md and BUILD.md whole from
their layouts in `layouts/`. RECON's Draft plan rows and glance count the
merges. Every table comes from a fact: the glance counts
from plan.json and the merges on main, the bead graph from plan.json, each
bead's row with its brief's Proves and Checks and the tests its merge
added, the Read queue from gate-log.md, Seen failing from each brief's
Break and Message, shared setups from `harness/support/`, the Merge
timeline and its Gantt bars, the Reserve table and every line of
`reserve.log`. After `read <id>` or `rework <id> <why>` the next render
shows the Read queue row as Read. The docs agent writes only what needs a
reader, as records: the glance's one line, the Harness layers lead, Tests
key lines, and a row note where the script's note misses something. A hand
edit to BUILD.md is gone at the next render. `gate-log.sh queue` prints
the queue as the rows show it:

```bash queue
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-gate/gate-log.sh" queue --framer "$ROOT/.framer"
```

### Guide and questions

You alone write `.framer/guide.md` and `.framer/questions.md`, through your
framer-build-docs agent during the build. Frank reads
them while workers run, and presents and defends the harness from them in
the dialogue after the build. `docs-render` names each merged bead on their
`Updated:` lines within seconds of its merge. The agent rewrites the prose
in its next pass, and one pass covers every merge since the last.
framer-gate shows no bead while `framer.sh docs-stale --lag` names a merge
older than `DOCS_LAG`.

1. Read what `framer.sh docs-stale` names: each bead's brief in `.framer/briefs/`, its description and its merged code on main.
2. Rewrite `guide.md` in its template's format, keeping the comment at the top. Every section, not only the new bead's rows. The Architecture paragraph must stay true of main. Name every merged bead by id. Known gaps lists every deferred bead and each brief's guesses that still stand.
3. Update `questions.md`: add the probes the new code invites, under the four groups, and fix any answer the merge made wrong. Each answer points at code as `path:line` or at an entry id. Draw failure modes from each brief's Break and the evidence's Findings. Its `Updated:` line names every merged bead by id.
4. Run `framer.sh docs-stale --prose` again. Its ids are the ones your docs.log line must name.

Write both for a reader who knows testing but not this SUT. Give counts, not
adjectives, and tag a claim no file backs `[claude]`.

### wrap

Writing has stopped. Start no new worker. Wrap reports done by CHECK_STOP
plus `WRAP_MINUTES` (default 10). `framer.sh wrap-left` prints the seconds
left. In an unclocked run (`CLOCK=unclocked` in `run.env`) wrap gets up to
4 hours, and its mutation run, trace and docs pass each get budgets in
minutes, not seconds. Run each long step, `mutinc.sh wrap` and `trace.sh
wrap`, as a detached job (testFramer-own.256), since a Bash call stops at
10 minutes and Claude Code stops a background task after about 32. The
mutinc-wrap and trace-wrap snippets below start each as a job of the same
name. Then start `framer.sh job wait <name>` with the Bash tool's
`run_in_background`. Exit 3 means it still
runs, so start another wait. Exit 0 means it ended, with its exit code in
the line and its output in `.framer/logs/jobs/<name>.log`. Exit 4 means it
died. The measure watch starts it once more, so run `framer.sh watch
check` and start another wait. If it dies again, the page shows a block. Wrap ran 15 minutes in run 9, 10 of them a model rewriting BUILD.md
and PRESENT.md whole while the status said docs catch-up. So the docs are
written once, from the final state, under a budget, and wrap never waits on
a docs backlog. Run `framer.sh status "wrap: <step> done"` after each
numbered step and each Gain and Trace step. The status line and the viewer move only when it runs.
In run 8 the mutation after-run left it 16 minutes stale, so start
`framer.sh pulse` with the Bash tool's `run_in_background` before step 3.
It rewrites the status line every minute with the last event, the minutes
since and the after-run's count, and it turns off at done. It exits only
when stopped, so its exit needs no reply.

0. Run `framer.sh park`. It marks the stop, so the gate's merge refuses from now on (testFramer-own.167). It defers each pulled reserve bead that hasn't merged, with the note `started, not finished`, and each bead awaiting read, with `not merged, stop reached`. Each keeps its worktree and branch, unmerged. No bead merges after CHECK_STOP. In run 9 the gate merged one after wrap had deferred it.
1. Never gate and never wait for a worker. Stop each live worker and any framer-build-docs agent with TaskStop. A late reply needs no answer.
2. Run `framer.sh defer-rest`. It defers every unfinished bead with the note `[claude] not reached before writing stopped at T+<mm>`, and takes off any `needs-frank` label. A bead still awaiting read stays as it is. A deferred bead asks Frank nothing, a capability no one started included. Never label it `needs-frank` or raise a block for it. Step 9 counts it among the deferred.
3. Run the suite on main. `harness/run` leaves out each SUT test in `.framer/slow.txt`, the tests over the slow-test cap. If that file has a line, start framer-recon-slow with the prompt `ROOT=<root>` and `PHASE=wrap` as soon as the suite ends. It reruns them once if the time left allows, and otherwise writes `WRAP: not run at wrap`. Wait for its reply before step 6. BUILD.md and PRESENT.md give each slow test its `WRAP:` result from `recon/slow.md`, or say `not run at wrap`, never passing without a `WRAP:` pass. `run-log.sh` keeps its whole output in `.framer/logs/wrap-suite.log`, or `wrap-suite.2.log` and on for a rerun. Cite that path with any failure you quote. Never delete a log under `.framer/logs/`.

   ```bash suite
   ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
   F="$ROOT/.claude/skills/framer-run/framer.sh"
   if [ -x "$ROOT/harness/run" ]; then bash "$ROOT/.claude/skills/framer-work/run-log.sh" wrap-suite -- env FRAMER_BEAD=main "$ROOT/harness/run"; rc=$?; echo "exit=$rc"; bash "$F" status "wrap suite exit $rc" >/dev/null; else echo "harness/run missing"; bash "$F" status "wrap suite: harness/run missing" >/dev/null; fi
   ```

4. Measure what the harness added (Gain, below) and write `.framer/gain.md`, with the trace in the middle. First run `framer.sh watch repair-all` once, which reruns the scripted fix of each fault the measure watch holds open (testFramer-6w8.24). gain.md names any fault left beside the measure it broke. Don't wait for framer-recon-slow first. Run Gain step 1, the mutation run. Then run the trace (below) with one call, `trace.sh wrap`. Its per-test covers give the harness-alone coverage that Gain step 2 needs, so run Gain steps 2 to 4 after it. Never skip the trace or cut it for time. It sizes each step from the time left and keeps the docs pass's budget, so it always fits. In run 10 the session cut covers, reruns and kills "for time" with 8 minutes left, and PRESENT then claimed 0 redundant tests (testFramer-own.183). Then refresh the Explore data, so the viewer and PRESENT.md's Explore links show the wrap numbers:

   ```bash explore-wrap
   ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
   python3 "$ROOT/.claude/skills/framer-run/explore.py" "$ROOT"
   ```
5. Run the value audit. It holds every harness test on main to the gate's pins-wording rule. A test whose only assertions are strings copied from the code, with no doc, entry or pick behind them, misleads its reader about what matters (testFramer-own.139). The docs pass flags each test it names in PRESENT.md's Gaps and skips.

   ```bash value-audit
   ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
   python3 "$ROOT/.claude/skills/framer-run/survivors.py" audit "$ROOT" | head -1; grep -P '\tpins-wording\t' "$ROOT/.framer/value-audit.tsv"
   ```

6. Write the final docs once. Run `framer.sh docs-final`. In seconds it runs `framer.sh reserve` and `framer.sh survivors`, then renders BUILD.md and PRESENT.md whole from `.framer/docs/facts.json` and the prose records in `.framer/docs/prose/BUILD.json` and `PRESENT.json` (testFramer-y7n). Every table comes from a fact, Coverage gain and Why each test exists included. Each prose slot still empty says it's pending, and `framer.sh prose todo PRESENT` and `prose todo BUILD` list them. Then start a framer-build-docs agent with the Agent tool and `run_in_background`, with the prompt `ROOT=<root>` and `PHASE=wrap`. Start `framer.sh docs-wait <WRAP_DOCS_SECONDS>` with the Bash tool's `run_in_background`, from run.env (default 240). It caps itself a minute before the wrap deadline. When it exits with `budget ... reached`, stop the agent with TaskStop. Either way run `framer.sh docs-final --close`, which renders each prose slot still pending in BUILD and PRESENT as one line saying the budget cut it. Run `framer.sh docs-check BUILD PRESENT` once. Fix what takes under a minute and name the rest in step 9.
7. Run `framer.sh record wrap`. It refuses with `STOP:` lines while recon's mutation run scored no mutant or checked decisions measured no probe (testFramer-6ew.5). Then don't close framer-run. Tell Frank each line, fix it, and run it again.
8. Run `bd close framer-run --force --reason "harness/run on main: <counts, or the exit code>"`. Deferred children count as open, so `--force` is required.
9. Tell Frank in seven lines, and add an eighth for any docs-check line left or section the budget cut: beads closed, merged auto and read live, the read queue still unread, beads deferred, reserve beads merged, started and left, the suite result, and the gain line from `gain.md`. Point him at `.framer/PRESENT.md` and the URL `framer.sh viewer` prints.

### Reserve

The planner keeps a ranked reserve of complete test beads the cut left out,
labelled `reserve`, each with a `Reserve: rank <n>, estimate <m> min` line.
`framer.sh dispatch` pulls one whenever a worker slot is free and no planned
bead is ready, at any point in the build, if T + its estimate +
`GATE_MINUTES` + `WRAP_BUFFER` is under CHECK_STOP. It takes rank order,
skipping a bead that won't fit for a lower one that will. It records why it
passed one over. A pulled bead loses `reserve` and gains `test` and
`pulled`, so from then on it's an ordinary test bead for the worker and the
gate. The stage stays build while a reserve bead fits, even with nothing
else open.

Estimates calibrate from this run. Until 2 test beads have merged, a reserve
bead's estimate is the planner's. Then it's half the planner's and half the
run's median minutes per merged test bead, claim to merge less Frank's read.
`framer.sh reserve` prints that rule in one line, then each reserve bead
with its state, estimate and, while it waits, the reason it hasn't gone.
It writes the same to `.framer/reserve.tsv`.

Frank's four reserve words are the only reserve commands. Never offer
another. A held run with a planned reserve bead that would fit stays in
build, so a hold never ends the build early.

"hold" stops every pull from now on:

```bash hold
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-run/framer.sh" hold
```

"pull <bead-id>" makes that reserve bead the next pull, even under hold. It
still goes only if it fits before CHECK_STOP:

```bash pull
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-run/framer.sh" pull <bead-id>
```

"hold survivors" stops only survivor beads, made or pulled. Planned
reserve beads still go:

```bash hold-survivors
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-run/framer.sh" hold survivors
```

"resume" undoes `hold` or `hold survivors`:

```bash resume
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-run/framer.sh" unhold
```

### Survivor beads

When the reserve runs dry with time left, dispatch turns surviving mutants
into reserve beads and pulls them (testFramer-own.122). It's the same rule
as a pull: a survivor bead goes only if T + its estimate + `GATE_MINUTES` +
`WRAP_BUFFER` is under CHECK_STOP. Its estimate is `SURVIVOR_ESTIMATE`
(default 10), calibrated like the planner's. `SURVIVOR_BATCH` (default 2)
are made at a time. At most `SURVIVOR_QUEUE` (default 3) survivor beads are
open, in progress or blocked at once, and no more than the time left can
finish one after another. In run 9, 18 waited for a read at once and all 3
workers sat idle (testFramer-own.162). Beads awaiting read count only past
`SURVIVOR_READS` (default 3). In run 10, 3 awaiting read held the queue
full and workers averaged 0.4 of 3 from T+29 to T+60 (testFramer-own.185). The stage
stays build while one would fit. Frank's hold stops it too. You never write
these beads yourself.

- The survivors come from `gain/survivors-before.tsv`, plus any `survivors-after.tsv` adds.
- Behavior and documented-message survivors become beads.
- Setup code ranks last, such as the argparse or logging setup.
- Then RISK files, then functions that validate input or move data.
- Then each function's first pick, then hotspot rank.
- Wording-only and likely-equivalent ones go to `gain/survivors-accepted.tsv` with their reason. They never become beads.

Survivor beads that kill few mutants buy little more of the same. When the
last 3 merged survivor beads killed under `SURVIVOR_MIN_KILLS` (default 2)
each, a refill puts high-risk files no harness test runs first: a RISK
file, a hotspot or a function with stakes. Its first `reserve.log` line
says so. In run 9 the survivor beads killed few each, while all 1,094
mutants in `ios_handler.py` sat in code no test ran (testFramer-own.174).

Untested code in a RISK file or hotspot is a candidate too
(testFramer-own.185). A no-tests mutant that no merged test reaches, outside
setup code, makes an `Untested` bead for its function, labeled `uncovered`.
It's a characterization unless an entry backs it, and the kill check runs
its mutants. Each refill puts one untested function after each survivor
function, and with the low-yield steer, untested functions go first. A
survivor main already kills is skipped: a killed row from the per-merge
run, a kill trace, or a kill check's test already on main. In run 10 two
refills named mutants main already killed, and android_handler's 2,134
no-tests mutants never became a bead.

A fixture gap comes before any survivor (testFramer-28x). `starved.py`
finds blocks whose guard ran and whose body never did: a loop over rows
that came back empty, a nothing-guard that returned early, or an if on a
row field the data never held. Blocks of `STARVED_REFILL_MIN` (default 10)
statements or more, behind a `harness/support/` fixture the reaching tests
import, make a `Fixture gap` bead labeled `starved`. It extends that
fixture and adds one test that asserts what a reader sees. Its Driver
names each block as a `hole`, so the kill check and TRACE read it as
usual. One bead holds up to `SURVIVOR_GROUP` blocks of one fixture, and no
second one starts while a bead owns that fixture. In run 12, android_db
wrote text messages only, and one extension plus one test reached 148 more
statements of android_handler.py (rehearsals/leverage-1).

- argparse help, description and epilog text is wording-only.
- An argparse `dest=None` the flag fills back is likely equivalent.
- An argument the callee only logs is wording-only.
- An exit code change is behavior, even beside a log line.

A test is documentation, so a survivor bead must assert something a user
or caller would notice (testFramer-own.139). In run 8, 11 of 12 survivor
beads failed that bar. In run 9 two beads pinned a file name the callee
only logs, and triage hid `SystemExit(1)` to `SystemExit(None)` as wording
(testFramer-own.169). `survivors.py` applies mutants.py's triage again to
an older survivors file.
- A survivor a bead names, or a merged bead's kill check killed, is skipped.

A bead covers one function (testFramer-own.162). It holds the function's
best candidate and up to `SURVIVOR_GROUP` (default 4) of its candidates
that the same entry backs, since one test of what the function decides
often kills them together. A function with a survivor bead not closed
waits for it. Run 9 made one bead a mutant, 14 of them in one class.

Each bead names its mutants (file, line, change) and the behavior to
assert, with `Driver: survivor <id>, survivor <id>`. Its brief says to
assert what a caller sees and no log or message text the Oracle entry
doesn't give. Its Oracle is the entry that backs the line. A documented message with no entry gets a new doc entry
citing the doc and the message. Anything else gets a char entry, and the
test is Kind characterization. Its Files line never collides with a bead
that isn't closed. Each draft passes check-plan and provenance.py's rules
before bd sees it. The drafts stay in `.framer/beads/survivors/`.
`reserve.log` gets `from survivor <id>: <behavior>` for each one, with the
other mutants it holds.

The gate's kill check runs every mutant a survivor bead names against its
branch with `trace.sh kills`. A test in a file the branch changed must fail
under each one, and the check prints a `killed` or `survived` line for each.
One that dies only under tests already on main, or not at all, sends the
bead back for rework. The check also runs a few more candidates, for every
test bead, so a merge that kills other survivors takes them off the list. Each result goes to
`gain/survivor-kills.tsv`. It needs the commands that put one mutant in
`$TREE/$MUTANT_FILE` and undo it. The apply-mutant verb comes first: when
the mutation run proved it (`.framer/scripts/INDEX.md`, testFramer-2fw.6),
the check calls it, and you write nothing. Without it, `.framer/kill-apply`
and `.framer/kill-restore`, and without those, the mutmut commands in Trace
step 3. Never write those two files for a run that has the verb. For Stryker4s, `stryker.py apply` patches
the mutant in from its report's location and replacement, as
framer-recon-mutation's Stryker4s section gives it.

`framer.sh survivors` prints a count line, then each survivor as turned
into a test (killed, survived the kill check, or open), killed by another
test, accepted with its reason, or left. It writes the same to
`.framer/survivors.tsv`. PRESENT.md's Reserve section gives each survivor
a row from it.

### Gain

`.framer/gain.md` is what the summary docs show as what the harness added:
coverage before (recon's baseline), harness alone, both, the gain overall
and per risk module, and the mutation score before and after when a
baseline exists, for all mutants and for the meaningful ones alone. The per-file numbers live in `.framer/gain/`, one TSV per
run, in the format `cov2tsv.sh` writes. With no SUT tests there's no
`before.tsv`, and before is 0%.

1. If `.framer/logs/mutation/inc/tool.env` exists, the incremental run
   has rerun the mutants after each merge (testFramer-own.149). Run
   `mutinc.sh wrap` in place of PHASE after. It stops any per-merge job
   before its next batch, processes any merge left, then runs the mutants a
   merge reached since their last run, then any no merge reached, all
   within `MUTATION_AFTER_BUDGET` minutes of the call. It skips the dead
   ones, killed before or by a kill check. Each batch's rows land as the
   batch ends, so a cut run keeps them. It rewrites `mutants-harness.tsv`,
   `mutants-after.tsv` and `survivors-after.tsv` on the same ids recon ran,
   with `killed-before` and `not-reached` rows for the ones it needn't run.
   It prints its counts and its time. Give the Bash call a timeout past the
   budget, or run it in the background and wait on it. In run 10 wrap
   waited 7 minutes for a merge job, and the after phase died mid-batch
   (testFramer-own.181). On exit 3 the copy was never set up, so go on as below.
   Its extra mutants past recon's are none, since it reruns recon's alone.
   A status line that ends `FAILED: <why>` means a per-merge run's tests
   didn't collect or a harness requirement didn't install
   (testFramer-own.161). gain.md then gives no after score, only `After:
   FAILED` and the reason, and PRESENT.md's mutation row says Failed with
   it. In run 9 that run broke at T+26 and the after score read 793 against
   792 before, while the kill checks had verified 31.

   ```bash mutinc-wrap
   ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
   bash "$ROOT/.claude/skills/framer-run/framer.sh" job start mutinc-wrap -- bash "$ROOT/.claude/skills/framer-recon/mutinc.sh" wrap "$ROOT"
   ```

   Otherwise, if `.framer/gain/mutants-before.tsv` exists, start framer-recon-mutation
   first, through the Agent tool, with the prompt `ROOT=<root>` and
   `PHASE=after`. It reruns the mutants recon ran, in the same order,
   against the harness, then goes further down the queue while
   `MUTATION_AFTER_BUDGET` lasts. Both scores count only the mutants both
   phases ran, and gain.md says how many it didn't reach (testFramer-own.142).
   gain.md reports the extra ones apart, since they have no before score.
   It stops 3 minutes before the end of the build, or at its budget. For mutmut it loads
   `mutsub.sh --always` first, so a mutant the harness reaches through a
   CLI process can be killed (testFramer-own.107). It writes
   `gain/survivors-after.tsv`, each survivor marked behavior, documented
   message or wording-only, for the reserve (testFramer-own.122).
2. Harness-alone coverage is the union of the trace's per-test covers.
   `trace.sh wrap` writes it with `covunion.py`, as
   `.framer/logs/gain/harness.json` (or `harness.info`) and
   `.framer/gain/harness.tsv`, and prints `harness coverage from the
   per-test reports`. Never run the harness again for it. In run 12 that
   agent run missed the CLI child and read `__main__.py` at 0 lines, while
   the per-test covers gave 239 (testFramer-7qn). If it printed `harness
   coverage is a lower bound`, some tests have no report. They're in
   `.framer/gain/harness.missing`, and gain.md says so. For node's lcov it
   also writes `.framer/gain/before-branches.tsv`, so before, harness alone
   and after count one set of branches (testFramer-6w8.29). Only when there's
   no `.framer/cover-run`, so the trace's covers came from test contexts,
   run the harness alone as below, before `trace.sh wrap`.

   Run the harness alone under the SUT's coverage tool, the way
   `recon/coverage.md` and the `coverage` block in `picks.md` say, with data and reports
   under `.framer/logs/gain/`. When `recon/coverage.md` has a
   `SUBPROCESS: coverage includes` line, pass the same rig config file, as
   `--cov-config=<path>`, so the CLI the harness runs is measured too. Coverage must start before the harness
   imports the SUT. A plugin that imports it first loses those lines, and
   on one library that read 17.5% in place of 35.0%. Turn on branches and
   per-test contexts, so the one run gives gain.md its branches and the
   trace table its Covers. For pytest-cov that's `--cov-branch
   --cov-context=test`. Keep the data file and the JSON report. Then write the TSV:

   ```bash gain-harness
   ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
   bash "$ROOT/.claude/skills/framer-recon/cov2tsv.sh" "$ROOT/.framer/logs/gain/<report>" "$ROOT" <dir the tool ran in> > "$ROOT/.framer/gain/harness.tsv"
   ```

3. If the tool can combine recon's data in `.framer/logs/coverage/` with
   the harness's, write that report to `.framer/gain/combined.tsv` the same
   way. If not, leave it out. `gain.sh` then counts a line as covered
   unless both runs missed it.
4. Wait for the mutation run's reply, or until 3 minutes before the end of
   the build, then write the file. A run still going gets no after column.
   Its `watch check --wrap` makes a wrap measure job that never ran, or
   ended without its result, a fault that gain.md names (testFramer-6w8.27).
   A coverage kind whose before, harness-alone and after numbers can't all
   hold reads not measured in gain.md, with the three numbers and why, and
   the watch blocks on it (testFramer-6w8.29).
   The mutation table has a row per risk module, a `(hotspot)` row per
   file the hotspots added, then `All` and `Meaningful only`.

   ```bash gain
   ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
   bash "$ROOT/.claude/skills/framer-run/framer.sh" watch check --wrap > /dev/null
   bash "$ROOT/.claude/skills/framer-run/gain.sh" "$ROOT/.framer" > "$ROOT/.framer/gain.md" && sed -n 3p "$ROOT/.framer/gain.md"
   ```

### Trace

`harness/TRACE.md` ships with the harness, with `harness/trace.tsv` for
scripts. It has one row per harness test: its provenance block, read from
the test, plus Covers, Reruns and Kills, which scripts measure. Never write
a measured field yourself. `trace.sh` below means
`bash "$ROOT/.claude/skills/framer-run/trace.sh"`. Each step writes under
`.framer/logs/trace/`, and a step that didn't run leaves its column `not measured`.

Run all four steps with one call. `trace.sh wrap` runs covers, reruns and
kills from the cover-test and apply-mutant verbs, else `.framer/cover-run`
and `.framer/kill-apply` (or the gain run's
contexts and the mutmut copy), each under a share of the time `wrap-left`
gives after the docs budget, then writes the table. It prints one line per
step, and `NOT MEASURED: <why>` for a step it couldn't run, with exit 1.
Name each such line to Frank in step 9. Fix its cause and run it again if
the time left allows. Steps 1 to 4 below say what each step does, for a
rerun by hand. Commit the table either way. Last, it runs checked
decisions (`checked.py run`, testFramer-6ew.1) in what's left, capped at
`CHECKED_SECONDS`. It forces each decision in the risk modules the other
way in a copy of the SUT and reruns only the tests that reach it. Gain's
Checked decisions section, the report page and Explore read its
`.framer/checked/` files. It reports and writes no test.

```bash trace-wrap
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-run/framer.sh" job start trace-wrap -- bash "$ROOT/.claude/skills/framer-run/trace.sh" wrap "$ROOT"
```

When `framer.sh job wait trace-wrap` exits 0, its line carries trace.sh's
exit code. Commit the table either way:

```bash trace-commit
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
git -C "$ROOT" add harness/TRACE.md harness/trace.tsv && git -C "$ROOT" commit -qm "framer: trace table"; sed -n 3p "$ROOT/harness/TRACE.md"
```

1. Covers. Contexts see only code the test process runs. When a harness
   test reaches the SUT through a server or a subprocess, as an API or
   CLI test does, run each test alone instead, with the gain run's
   coverage command narrowed to `$ROOT/$TEST_FILE::$TEST_NAME` and its
   report sent to `$OUT`. It stops after `TRACE_COVER_SECONDS` (default 180).

   ```bash trace-covers-each
   ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
   bash "$ROOT/.claude/skills/framer-run/trace.sh" covers "$ROOT" --run '<the gain coverage command for one test, writing JSON or lcov to "$OUT">' --reuse "$ROOT/.framer/logs/mutation/inc/covers"
   ```

   `--reuse` copies the report each merge's run made for a test whose file
   hasn't changed since, so only the rest run. `.framer/cover-run` holds the
   per-test command the merges used. Each test gets what `harness/run` and
   its layer give it: the `HARNESS_` and `FRAMER_` variables, `test.env`,
   each `env.sh`, the layer's `requirements*.txt` and a startup hook in
   `$FRAMER_ROOT/.venv` for a CLI the test starts. A test that records no
   SUT line, or whose JUnit says it failed or never ran, is an error, which
   TRACE shows and `covers` exits 1 on. Fix the cause, never the row. In
   run 9, 12 of 40 tests had no footprint (testFramer-own.172).

   When every harness test runs the SUT in process, read the gain run's
   contexts instead. That needs no extra run and no coverage install.

   ```bash trace-covers
   ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
   python3 "$ROOT/.claude/skills/framer-run/trace.py" covers "$ROOT/.framer/logs/gain/<data file>" "$ROOT/.framer/logs/gain/<json report>" "$ROOT" > "$ROOT/.framer/logs/trace/covers.tsv"
   ```

2. Reruns. Run `trace.sh reruns "$ROOT" --reuse "$ROOT/.framer/logs/mutation/inc/reruns"`.
   It reuses the last merge's reruns when they ran on main's harness as it
   stands. Otherwise it runs `harness/run` on main
   `TRACE_RERUNS` times (default 3) and counts each test's passes from
   JUnit, so it works for any tool. Reruns happen here, not at the gate,
   since a gate rerun would hold every merge while Frank waits.
3. Kills. Once the mutation run's after phase has replied, run each mutant
   the harness killed against every test. A mutation tool stops at the
   first failing test, so its own results can't name the killer. For each
   mutant, `trace.sh` puts it in a worktree's SUT, runs every layer and
   keeps the JUnit. Files take turns in proportion to their counts, so
   every risk module gets sampled. It stops starting mutants after `TRACE_KILL_SECONDS`
   (default 240). For mutmut, `mutapply.py` (the `$MUTAPPLY` that
   `trace.sh` sets) copies the mutant from the mutation copy's `mutants/`
   into the tree. `mutmut apply` puts a method's mutant in the first method
   with its name in any class, which broke run 11's kill check. A mutant
   whose apply changes code outside its function, or whose tests fail to
   collect, is not run, never survived. Run it as
   written, never inside `devbox run`. That expands the quoted `$ROOT` and
   `$MUTANT` in its own shell before `trace.sh` sees them, so in run 7 every
   apply ran in `/.framer/logs/mutation/work` and no test was named. The
   `shellenv` line puts devbox's tools on PATH instead, and `trace.sh`
   refuses an `--apply` that never reads `$MUTANT`.

   ```bash trace-kills
   ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
   eval "$(devbox shellenv -c "$ROOT")"
   bash "$ROOT/.claude/skills/framer-run/trace.sh" kills "$ROOT" --reuse "$ROOT/.framer/logs/mutation/inc/kills" \
     --apply 'cd "$ROOT/.framer/logs/mutation/work" && python3 "$MUTAPPLY" apply "mutants/${MUTANT_FILE#sut/}" "$TREE/$MUTANT_FILE" "$MUTANT"' \
     --restore 'true'
   ```

   `--reuse` keeps each merge's trace of a mutant no later merge's tests
   reach, and runs the rest. Another tool needs a command that writes one mutant into
   `$TREE/$MUTANT_FILE`. With none, skip this step.
4. Table. Write it and commit it to main with the harness. Its
   Redundancy section gives each test its unique kills, unique lines and
   branches, and a verdict: weak (no kill), keep, or redundant (no unique
   kill, line or branch). A keep whose kills all fall to one other test is
   flagged as one mutants can't distinguish. PRESENT's Redundant tests lists
   both kinds with Explore links (testFramer-own.174). Kills come from
   trace.sh and from the kill matrix each merge job builds. A weak or
   redundant verdict needs 20 mutants run against the test
   (`TRACE_KILL_MIN`), or every mutant on its lines when fewer. Below that
   it reads not measured. Run 10's TRACE called a test redundant on 7
   mutants, though it alone killed one of them (testFramer-own.195).

   ```bash trace-table
   ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
   bash "$ROOT/.claude/skills/framer-run/trace.sh" table "$ROOT" && git -C "$ROOT" add harness/TRACE.md harness/trace.tsv && git -C "$ROOT" commit -qm "framer: trace table" && sed -n 3p "$ROOT/harness/TRACE.md"
   ```

### done

Run `framer.sh alarm stop`, `framer.sh events stop`, `framer.sh inbox stop` and `framer.sh pulse stop`, then `framer.sh status "run over"`. Leave the desk and the steward running, so the page can still take requests and a hand-back after the run. Show the
status line and stop. The alarm also turns itself off within a poll of
done, so a line saying `alarm off` or `alarm stopped` after this needs no
reply.

## Dictation

You alone offer dictation, in every stage. Check after each lane result and
each pass: when `framer.sh url` prints a URL, `BUILD_START` is set and
`bd show framer-e2e` fails, offer once: `T+mm SUT is up at <url>. Say "dictate" to walk it.`
When Frank says "dictate", at any point, invoke framer-dictate.

## Frank's adjustments

Frank's words are the ones in the contract's table (section 3 of
`docs/design/skills.md`, copied in the manual): the pick answers, `dictate`,
`go`, `edit`, the gate's words, `read <id>`, `rework <id> <why>`, the three below, `hold`,
`hold survivors`, `resume` and `pull <bead-id>` (see Reserve), and
`answer <words>` for a needs-frank question. Never offer or act on a
command outside that list, and never offer a batch, such as `accept all
five` or one line that answers several beads. Offer each bead's words on
their own. Anything else is a question, so answer it or ask what he means.

Append one line to `.framer/run.env`. Never edit a line.

"cap 3":

```bash cap
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
echo "UNREAD_CAP=3" >> "$ROOT/.framer/run.env"
```

"clock started 14:05":

```bash clock-started
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
echo "BUILD_START=$(date -d 14:05 +%s)" >> "$ROOT/.framer/run.env"
```

"extend 10":

```bash extend
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
. "$ROOT/.framer/run.env" && echo "CHECK_STOP=$((CHECK_STOP + 10))" >> "$ROOT/.framer/run.env"
```

## Frank's page

Frank answers from the viewer page. Its buttons post his words to the
viewer's server, which appends each one to `.framer/inbox.tsv`. The desk
(`desk.py`, one per run, started by `framer.sh viewer`) reads each new line
within 2 s and routes it once, whether or not you're busy (testFramer-6w8.1).

- The desk applies these itself, replies on the page and logs an `applied` event:
  - a `pick:<key>` answer. A plan question also runs the upgrade line
  - `answer <words>` (the unblock-frank line) or `drop <why>` (drop-blocked) on a needs-frank bead
  - `go`, then `record approve`
  - `hold`, `hold survivors`, `resume`, `cap <n>`, `extend <n>`, `propose ...`
  - `stop at T+<n>` and `stop now`
  - `handback`, the Hand back button on PRESENT at wrap or done. It starts `framer.sh handback start`, a job, and the page shows `.framer/handback/SUMMARY.md` when it ends (testFramer-6w8.16)
  - `block <id> <words>`, through `blocks.py answer`
  - a gate word on a bead that isn't under read, which gets its `refused:` line
- `say <words>`, `edit <words>` and `rework <id> <why>` on a merged bead go to the steward (testFramer-6w8.4), which replies itself. On a `replan done` event, show the new graph as in approve and ask `go` or `edit` again. While `.framer/logs/steward-replan.pid` is live, don't start the plan job.
- The rest come to you as `event <eid> queued inbox <id> <target> <command>`. Take the `inbox ...` part as Frank's message, word for word:
  - Target `bead:<id>`: a gate word on the bead under read, as framer-gate's Answer says. Run its answer-check line first (testFramer-own.230). A `drop <why>` for a bead awaiting read that isn't the live one: invoke framer-gate with the id, and take the drop as his answer once it shows the bead.
  - Target `-`: `read <id>`, `pull <bead-id>`, `clock started HH:MM`, `dictate` or `done`, as in Frank's adjustments.
  - `fix` on a `pick:fail-<test>`: record it with `framer.sh pick`, then do picks item 5.
  - Reply with the inbox-done line. Never act on a line twice.
- An `applied`, `steward` or `handback` event needs nothing from you. Run `framer.sh stage` and go on.
- If a `say`, `block` or desk word reaches you as a raw inbox line, the desk was down. Run `framer.sh desk start` and leave the line to it.

`stop at T+<n>` appends `CHECK_STOP=<n>` to run.env, so the build keeps
taking work until then and wraps. `stop now` also appends `WORKER_CAP=0`:
nothing new starts and nothing more merges. BUILD_START never moves
(testFramer-vs7).

In an early run the desk starts the build clock on the first page command,
since a page command is Frank's first message as much as a typed one.
Never tell him to type in the terminal to start it.

Drop-blocked, for a needs-frank bead Frank drops. Its worktree stays:

```bash drop-blocked
bd update <id> --status deferred --remove-label needs-frank --append-notes "$(cat <<'EOF'
[frank] dropped: <why>
EOF
)"
```

Upgrade, after Frank answers a plan question, with its key in place of
`<key>`. Each open test on the entry turns Kind spec with the pick on its
Driver. A merged one gets a test bead that re-routes its provenance block
(testFramer-own.171):

```bash upgrade
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-plan/upgrade.sh" <key>
```

Propose, for an Ask panel proposal:

```bash propose
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-run/framer.sh" propose <<'EOF'
<kind> <what> <why>
EOF
```

After acting, give the one-line reply you'd give him in the terminal, on
stdin, so the page shows it beside the command. A command the stage can't
take gets a reply that says why. Never act on a line twice.

```bash inbox-done
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-run/framer.sh" inbox done <id> <<'EOF'
<your one-line reply>
EOF
```

The server takes only the words in the contract's table, checks their
arguments and refuses shell metacharacters. It needs the viewer token and
a localhost origin, and it writes no other file.

## framer.sh commands

| Command | Prints or does |
|---|---|
| `stage` | first stage not done: setup, recon, picks, plan, approve, build, wrap, done |
| `clock` | `T+mm`, or `pre+mm` before BUILD_START, plus `unread n/cap workers w/max` during the build |
| `status [text]` | rewrites `.framer/status` and prints it |
| `picks` | each open pick key |
| `pick KEY ANSWER` | sets `Pick: ANSWER [frank]` under `## KEY`, then renders RECON.md |
| `url` | the stand-up URL for Frank's browser. Exits 1 until the lane writes one with a scheme |
| `go` | appends `PLAN_GO` once, after Frank's go |
| `unplan` | before go, deletes the run and its children for a revised plan |
| `dispatch` | after go, claims ready beads up to `WORKER_CAP`, prints ids. With a slot free and nothing ready, pulls the first reserve bead that fits |
| `reserve` | the estimate rule, then each reserve bead's state, estimate and reason. Writes `.framer/reserve.tsv` |
| `hold` | Frank's hold: appends `RESERVE_HOLD`, so no reserve bead is pulled |
| `hold survivors` | Frank's hold survivors: appends `SURVIVOR_HOLD`, so no survivor bead is made or pulled |
| `unhold` | Frank's resume: clears both holds |
| `pull ID` | Frank's pull: appends `PULL_NEXT`, so that reserve bead goes next |
| `park` | at wrap, marks the stop and defers each pulled bead not merged and each bead awaiting read, worktrees kept |
| `refill` | with the reserve dry and time left, turns the top survivors into reserve beads. Dispatch does this itself |
| `writer-refill [--measure] [N]` | Frank's pass on checked decisions: drafts up to N (20) test beads, one function's unchecked and unreached probes each, with their guards and doc passages, from `.framer/checked/` (`writer.py`, testFramer-6ew.2). `--measure` reruns `checked.py` first. Dispatch takes the beads like any test |
| `survivors` | each surviving mutant: turned into a test, killed, accepted with its reason, or left. Writes `.framer/survivors.tsv` |
| `kill-check ID` | runs each mutant a survivor bead names against its branch, then the live mutants on the lines its new tests run, in half of `GATE_MINUTES` (`KILL_CHECK_SECONDS`), so dup-check can judge them. A checked-decision bead's probes go first, through `writer.py check`. Exits 0 when all named ones die or the bead isn't a survivor bead, 1 when any survives or a new test isn't kept, with a `survived` or `not kept` line for each, 2 when it couldn't run |
| `resume` | claimed beads not awaiting read |
| `blocked` | blocked beads with their `needs-*` label |
| `defer-rest` | defers unfinished beads at wrap |
| `alarm` | in build or wrap, waits for the next checkpoint and prints it. Otherwise prints `alarm off` and exits |
| `alarm stop` | stops the running alarm, if any |
| `inbox wait` | waits for a page command, prints each new one as `inbox <id> <target> <command>`, marks it seen and exits. `inbox off` at done, `inbox idle` after `FRAMER_INBOX_WAIT` seconds (default 3600) |
| `inbox open` | each page command seen but not done |
| `inbox done ID [REPLY]` | marks page command ID done with a one-line reply, from stdin when not given |
| `inbox stop` | stops the running inbox watcher, if any |
| `job start NAME -- CMD...` | runs CMD detached, with its pid, exit code, output and command under `.framer/logs/jobs/`. `--again` in place of `-- CMD` reruns the stored command. Prints `job NAME started` or `job NAME running` |
| `job wait NAME [S]` | waits up to S seconds (540) for the job. Exit 0 it ended, 3 it still runs, 4 it died or never ran. Run it with `run_in_background` |
| `job status NAME`, `job stop NAME` | running, done with its exit code, stopped, dead or never started. stop ends a running job |
| `handback`, `handback start`, `handback status` | hands the tests back in the project's own layout (`handback.sh`): a clone at the tested commit, each test at its Map home with one Source comment, their entry point run, and `.framer/handback/` with `tests.patch`, `tests.bundle` and `SUMMARY.md`. `start` runs it as job `handback`, `status` prints its result |
| `answer-check TARGET ID` | `ok:` when a page gate answer's `bead:<id>` is bead ID under read, else the `refused:` reply, exit 1 |
| `pulse` | rewrites the status line every `FRAMER_PULSE_SECONDS` (default 60) with the last event, through a long wrap step. Off at done |
| `pulse stop` | stops the running pulse, if any |
| `record STAGE` | commits tracked `.framer/` files as `framer: record STAGE` |
| `docs-stale` | each merged bead `.framer/guide.md` or `BUILD.md` doesn't name, and each auto merge BUILD.md's Read queue lacks or shows in the wrong state. Exits 1 when it prints one |
| `docs-stale --lag S` | the same, less what a merge under S seconds ago left stale, which the docs render is catching up |
| `docs-stale --prose` | each merged bead the docs agent's last `docs.log` line doesn't name |
| `docs-render` | RECON.md and BUILD.md whole from facts and prose records, and the Updated lines of guide.md and questions.md. Calls during a render fold into one more |
| `docs-render recon` | RECON.md whole now, once report.md is final. `pick` and `record` render it too |
| `docs-final [--close]` | at wrap, BUILD and PRESENT whole from facts and prose. `--close` marks each slot the budget cut |
| `facts` | rebuild `.framer/docs/facts.json`, every value the docs show, with its source |
| `prose CMD DOC ...` | write, cut, drop, check, show, todo or review prose records (`prose.py`, `review.py`) |
| `docs-wait S` | waits up to S seconds, capped a minute before the wrap deadline, for the wrap docs pass |
| `wrap-left` | seconds left before CHECK_STOP plus `WRAP_MINUTES` |
| `unclock` | appends `unclocked.env`'s keys to `run.env` once, so the run has no 90-minute clock. Only time changes |
| `merge ID BRANCH` | the gate's merge into main. Refuses at CHECK_STOP or after `park`, exit 3. Exit 4 when a batch merged it already |
| `merge-batch BASE TIP ID...` | a batch's merge: main moves from BASE to TIP, under the merge lock and the same stop. Exit 4 when main moved |
| `post-merge ID` | after a merge, starts Explore's refresh, `mutinc.sh merge`, the pre-check and the measure watch in the background, and returns at once. Prints an `inc-setup:` line the first time the inc copy needs building |
| `watch [check]` | the measure watch (`watch.py`, testFramer-6w8.24): each place a measure didn't see the merged tests is a fault in `.framer/logs/watch/faults.tsv`. A known fault gets one scripted repair as a job, then its measure reruns. A fault with no repair, or one the repair didn't fix, raises a `measure-fault` block. post-merge and health.py run it |
| `watch repair F`, `watch repair-all`, `watch list` | start fault F's repair again (the block's retry), at wrap each open fault's fix once before the measures, or the open and blocked faults |
| `precheck` | in the background, runs the gate's checks and suite for each bead awaiting read but the one shown live, `GATE_JOBS` beads at once (default 4). Kill checks and suites run side by side while memory has room (`GATE_CHECK_MB`, `GATE_MEM_FLOOR_MB`, `GATE_HEAVY_JOBS`). Then it merges test-only beads that passed in batches of up to `GATE_BATCH` (testFramer-0sf) |
| `gate-wait [S]` | waits up to S seconds (default 300) for a bead's checks or suite to land, prints `precheck: <id> ready` and exits. Run it with `run_in_background`. One runs at a time |
| `docs-check DOC ...` | each problem in RECON, BUILD or PRESENT against `docs.md`. Exits 1 when it prints one |
| `viewer` | starts the doc server unless it's up, prints the viewer URL |
| `propose KIND ARGS` | files a bead for an Ask panel proposal: `test MUTANT WHY` drafts a test bead from that survivor for dispatch, `drop TEST WHY`, `reclass MUTANT CLASS WHY` or a mutant it can't draft files a bead labelled `ask` |
