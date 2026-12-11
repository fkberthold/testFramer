# testFramer user manual

You start one command, answer a handful of one-word questions, walk the SUT
once out loud and approve the plan. A test or capability whose scripted
checks all pass merges on its own and waits in BUILD.md's read queue for
you, capabilities first. The rig does
the rest: recon, the bead graph, workers in parallel worktrees, the merges,
three summary docs (RECON.md, BUILD.md and PRESENT.md) that you read in a
browser as the run goes and present from afterward.
At the end, `harness/run` on main runs every test the gate merged.

Depth lives elsewhere. The contract is [docs/design/skills.md](design/skills.md).
The VM is [docs/decisions/sandbox.md](decisions/sandbox.md). Session isolation
is [docs/decisions/config-isolation.md](decisions/config-isolation.md). Models
are [docs/decisions/models.md](decisions/models.md).

## 1. What the rig does

The rig builds a test harness for an unfamiliar repo under a 90-minute clock.
`framer` imports the SUT into a fresh working repo, starts Claude there, and
runs one entry skill. That skill sequences seven stages: recon, picks, plan,
approve, build, wrap and done. Recon fans out ten lanes and writes a one-screen
report. You make the determinations (CUT LINE, strategy and what the code should do)
from that report, and can change any default, such as a tool. Nothing is preset.

By default everything runs in a NixOS VM, because `--dangerously-skip-permissions`
lets SUT scripts run unprompted, and host Docker gives those scripts root. The
host is the fallback, one flag away.

## 2. Before the day

Prewarm the VM once, sign Claude in there, and check the machine the night
before. On the day, `preflight` runs again inside setup in under a second.

Run these from `~/repos/testFramer`.

1. **Prerequisites on the host.** Claude Code, devbox, bd, git, Docker, curl,
   jq and nix. `vm/.ssh/id_ed25519` must exist, since it pairs with the key in
   `vm/flake.nix`.
2. **Prewarm.** `./prewarm.sh` boots the VM, fills its caches, proves them with
   the network off, and shuts it down. The first pass took about 42 minutes.
   A re-run with no sample changes took about 5. It exits 1 and lists each gap
   last. The log is `vm/state/prewarm.log`. The VM disk image grew to about
   47 GB on the host. Run it again after any change to a profile sample.
   Options are `--only java,scala`, `--force` and `--keep-up`. Add
   `--sut <url>` when you know the SUT, so its dependencies and CI images are
   in the VM before the clock starts.
3. **Sign Claude in, in the VM.** `./framer login` prints a URL. Open it in the
   host browser, sign in, and paste the code back. This is the one gap
   prewarm can't close.
4. **Check the VM.** `./framer status` prints `VM: down`, or, when it's up, the
   Claude login line, memory and disk.
5. **Check the host.** `./preflight.sh --full ~/repos/<dir>` the night before.
   It took 4.3 s here, 17 checks, including a Docker Hub pull. Plain
   `./preflight.sh` is the fast set, 11 checks in about 0.3 s. Any `fail` line
   exits 1.

`prewarm.sh`, `framer login`, `framer up` and `framer down` weren't run for
this manual, since they boot the VM. Their times come from sandbox.md
`[claude] unverified`.

The VM has 6 cores and 6 GB. A cold boot to SSH took 12 to 19 s, and a VM
setup end to end about 5 s against 3 s on the host.

## 3. Launching

Use the VM with `--go`. Pick `early` if you can launch during the
introduction, and `late` if you launch when the build starts.

```
./framer ~/repos/<dir> github.com/<owner>/<repo> --go early
./framer ~/repos/<dir> github.com/<owner>/<repo> --go late
```

**early** runs recon unattended while the system is explained. Recon is done
when the build starts, so all 90 minutes go to building. Your first message
in the session starts the build clock.

**late** starts the clock at launch. Recon comes out of the 90 and must end by
T+15, so about 75 minutes remain for building.

**Unclocked.** Add `--unclocked` when the run has no 90-minute clock and
quality comes first. A demo run can take 3 hours or more.

```
./framer ~/repos/<dir> github.com/<owner>/<repo> --go early --unclocked
```

Setup appends `skills/framer-run/unclocked.env` to `.framer/run.env`. That
one file sets every time-shaped key, listed under run.env keys (section 7).
No gate or value bar changes. The build still ends when its work runs out,
and the stop at T+360 is a backstop. Mutation covers every source file of
the SUT, not the risk files alone. Prefer early mode. Recon's mutation run
gets up to 240 minutes before you start the build, and once the build starts
it stops by T+30, so it never holds a gate's suite. To turn a clocked run
unclocked mid-run, run `bash .claude/skills/framer-run/framer.sh unclock` in
the working repo. To narrow mutation back to the risk
files, append `MUTATION_SCOPE=risk` to `run.env`.

**An import the SUT doesn't declare.** When a scope call brings in code the
SUT imports but can't install, such as bond_pricing's `isda_daycounters`,
put its folder on the SUT's import path at setup. The folder stays outside
the working dir, pinned to a commit. Give the decision as the reason.

```
cd ~/repos/<dir> && python3 .claude/skills/framer-run/sutpath.py add . ~/.framer/vendor/isda_daycounters the user brought ISDA date mode into scope, 2026-12-09 19:03 UTC
```

It writes a `# sut-path:` mark and two path lines to `.framer/test.env`.
Commit that file. Every run of the SUT's code sources it: the recon lanes,
mutation, slow runs, `harness/run`, checked decisions and the gate's kill
checks. `devbox run` resets `PYTHONPATH`, so the run's `devbox.json`
init_hook adds the folder back from `FRAMER_SUT_PYTHONPATH`. A run set up
before 2026-12-09 lacks that hook. Copy it from
`templates/devbox/devbox.json`.

**Unattended.** Start the entry skill as `/framer-start-early unattended` or
`/framer-start-late unattended` when nobody will be at the gate. It appends
`UNATTENDED=1` to `.framer/run.env`. Capabilities merge on their own when
every check passes, attended or not. Every merge goes to
`.framer/gate-log.md`. A bead with a stop reason still waits for a live
read. `--go` doesn't pass the argument, so type the slash command yourself
or send it as the headless first message.

The SUT can be `github.com/owner/repo`, an https or ssh git URL, or a local
repo path. The working dir must be under your home, empty or missing, and no
directory in its path may be named `sut`. A VM working dir keeps its path
relative to home, so `~/repos/run1` on the host means `~/repos/run1` in the
VM.

**Without `--go`**, setup stops and prints the two launch lines. You then
start Claude yourself in the working dir. That's useful for checking setup,
or for launching from a second terminal later.

**`--host`** runs the same setup on the host. Use it only when the VM won't
come up or isn't prewarmed. Put `--host` first:

```
./framer --host ~/repos/<dir> github.com/<owner>/<repo> --go late
```

**The trust dialog.** A host launch shows "Do you trust this folder?" with
"No, exit" selected. Press Down, then Enter. Enter alone quits. A VM `--go`
launch has it pre-accepted and shows no screen before the skill. A VM launch
without `--go` still shows it.

Setup prints a time per step and finishes in about 3 s on the fixture:

```
working repo: /home/you/repos/framer-manual
import     0.0 s
quarantine 0.0 s
beads      2.2 s
devbox     0.0 s
install    0.0 s
setup done in 3.2 s
docs: http://localhost:18888/.framer/viewer/
```

The last line is where you read the summary docs (4.9). Open it in a
browser now. Each doc shows `isn't written yet` until its stage.

**Second terminal.** You type stakes and watch status from a second terminal.
For a VM run, open it with `./framer ssh ~/repos/<dir>`, which lands in the
working dir. On the host, `cd` there.

```
while sleep 5; do cat .framer/status; done
```

**Headless.** Drive a run with no terminal through one session that reads
your replies as stream-json from a FIFO. Don't start a new `claude -p
--resume` for each reply. A `claude -p` turn doesn't end while any
background task runs, and workers, recon runs and the alarm are all
background tasks. In run 7 that held the plan's approve for 9.5 minutes.
In a stream-json session each turn prints its `result` line and the next
message goes in whenever it's ready. Start it from the working dir:

```
mkfifo in
sleep infinity > in &
env -u CLAUDECODE claude -p --dangerously-skip-permissions --fallback-model sonnet \
  --input-format stream-json --output-format stream-json --verbose < in > out.jsonl 2> err.log &
```

Send each message as one JSON line, the first one `/framer-start-late` or
`/framer-start-early`:

```
jq -cn --arg t "go" '{type:"user",message:{role:"user",content:$t}}' > in
```

A turn ends when `out.jsonl` gets a line with `"type":"result"`. Read the
question in its `result` field. A background task that finishes later
starts a new turn by itself. To end the session, kill the `sleep infinity`
holding the FIFO open. `env -u CLAUDECODE` is needed only when you launch it
from inside another Claude session.

You can also answer from the viewer page alone (4.9). The inbox watcher is a
background task, so its exit starts the turn that takes your command. A
fixture run on 2026-12-04 took its picks, `go` and every gate answer from
the page after one FIFO message.

## 4. The run, stage by stage

This section is a runbook. Every message from the rig starts with the clock:
`pre+<mm>` before the build clock starts, `T+<mm>` after it, and
`unread <n>/<cap>` during the build. Answers are short. A single word is
enough at every pause.

### 4.1 Recon (unattended)

Recon runs ten lanes in parallel and asks you nothing. On the fixture it
reached a final report in 2 to 3.5 minutes. The history lane reads the
SUT's fix commits and the issues `framer` fetched with your `gh` login
before setup. With no `gh`, setup prints one skip line, and the lane reads
the commits alone.

1. In an early run, expect one line: `pre+0 early run. Type stakes into .framer/stakes.md any time. Your first message here starts the build clock.`
2. In a late run, expect: `T+0 What matters most in this system? One line each.` The rig does not wait for the answer.
3. While you listen to the introduction, add stakes in the second terminal, one per line. Every line counts as `[frank]`. Only these lines do. Recon's own guess at what matters most is tagged `[claude]`, and the gate never calls it your stake.

   ```
   echo 'Order totals must be right to the cent' >> .framer/stakes.md
   ```

4. In a late run you may answer the stakes question in the session instead. The rig appends your lines to `stakes.md`.
5. Do nothing else. A failed lane goes in its lane file and the status line, and recon carries on.

The tests lane runs the suite whole once, then fixes what the rig caused in
up to three rounds. Each round reruns only the failing tests. Once they pass,
or the rounds run out, one full run gives the final count. That run carries
coverage when the coverage lane can add it, and the coverage lane then runs
no suite of its own. Each run's log is `.framer/logs/tests-run-<n>.log`, and
`recon/tests.md` lists every run with its scope and seconds on a `Run:` line.

In a late run, picks appear as their evidence lands, before the report is
final. At T+15 the report goes final with any unfinished lanes named on
line 1. A failing stand-up then becomes the `standup` pick.

Before the lanes start, recon ranks the SUT's code files by git history
into `.framer/recon/hotspots.tsv`: bug-fix commits first, then commits that
changed no test, then churn. It takes under a second. The stakes lane, the
mutation run and the planner read it.

A mutation run starts in the background with the lanes, on the risk files
the stakes lane named plus the top 2 hotspots with a fix commit, best
hotspots first. It isn't a lane, so the report goes final without it and
COVERAGE says `mutation pending`. It builds a copy outside `sut/` while the
lanes run and waits for the tests and coverage lanes before it runs a
suite. Every suite run takes one lock, so two runs never share the
stand-up's database at once. It queues every mutant, spread across
functions and weighted toward boundary flips, `and`/`or` swaps, negations,
changed returns and arithmetic. It times a first batch of 20 and runs as
many more as fit in `MUTATION_BUDGET` minutes. It stops 14 minutes after
recon started (`MUTATION_MINUTES`) or at T+15, whichever is first. In an
early run it ends inside the introduction. With no SUT tests it's skipped.
The planner uses whatever finished.

The MUTATION line gives the score twice: all mutants, then the meaningful
ones alone. A mutant that replaces a value with None dies on the first
crash, so the first score reads high. Survivors go to
`.framer/gain/survivors-before.tsv`, each marked behavior, documented
message or wording-only, with a flag for a likely equivalent mutant. A
change to argparse help, description or epilog text, or a group title, is
wording-only even when the README quotes it. A `dest=None` that argparse
fills back from the flag is likely equivalent. Neither becomes a survivor
bead, and both leave the score. Survivor beads go first to functions that
validate input or move data, and setup code goes last. When a SUT test runs the SUT as a
process, such as a CLI by name, mutmut gets a rig-side hook so those tests
can kill mutants. Another tool can't see them, and the MUTATION line says
`blind to subprocess tests`.

### 4.2 Report and picks

The report is one screen, 24 lines or fewer. Each open determination follows
as its decision brief from `.framer/picks.md`: the question in plain words
with its terms explained, the doc's words and the code lines, the intent
and how sure it is, what each option's tests assert and what a user sees,
the recommendation and why, and what happens if you don't answer.
RECON.md shows the same brief in the pick's row note.

```
T+4 decide intent-doc-4 (intent):
Q: Can a user pick two device types at once?
...
Rec: doc [claude]
Unanswered: it stays open, and no test asserts either side.
```

1. In an early run, the rig shows the report, drafts a plan from the recommendations, and waits. Your first message starts the build clock. If the build has not started yet, say so and the clock stays off.
2. If the clock started earlier than your first message, say `clock started 14:05`.
3. Answer each pick with one of its options, or `ok` (or `rec`) for the recommendation. `all ok, take every rec` takes them all.
4. A longer answer is kept verbatim. Use it for a CUT LINE with a condition.
5. An `intent-<id>` pick asks what the code should do. For a doc and code conflict it offers `doc`, `code` or `ask`. `doc` makes tests hold the documented claim. A test that fails today on a real bug carries the layer's strict expected-failure marker, so the run still passes. `code` makes them hold what the code does. For a high-risk behavior nothing states, it offers `current`, the other reading, or `ask`. `ask` pins neither until you settle it. RECON.md's `What does the stakeholder mean?` section shows the intent behind every planned test.
6. If you add stakes after the report, the rig rewrites STAKES, HOLES and CUT LINE before the next pick.
7. A `fail-<test>` pick comes for each SUT test still failing after recon's fixes. `deselect` drops it from every later run of the suite, coverage and mutation included. `keep` leaves it as a known failure. `fix`, when offered, has the tests lane try the fix its evidence names. Anything the CI runner's OS provides, such as a compiler, zlib or a CLI tool, is the rig's to supply, and recon adds it through devbox. Only what can't be installed, such as a secret, a paid or remote service or special hardware, is left for this pick. RECON.md's suite row reads **Risk** when every failure left is of that kind, and **Failed** when one is a SUT bug.
8. The strategy is `risk` or `gaps`, and COVERAGE shows the class it rests on, as in `61% line via .coveragerc, risk 12%: thin`. For a none, thin or unknown suite it's a default, `risk`, with the class and its numbers as the reason. Only a mature suite asks it as a pick, with a full brief on the trade-off. To plan from the gaps anyway, say `strategy gaps`.
9. A pick is only for intent or stakes. The coverage method, test cleanup, isolation, each layer's tool and the property tool are defaults. Each shows as a `DEFAULT:` line in the report and a **Default** row in RECON.md, with its reason. Say so to change one, such as `coverage: coverage run`.
10. When the SUT's tests start the SUT as its own process, coverage follows that process without a SUT edit. COVERAGE then says `CLI subprocesses included`, or names the blind spot where the language's tool can't.
11. A SUT test slower than `SLOW_TEST_SECONDS` stays out of the fast runs after the first full run: the tests lane's later runs, coverage, each mutant, and `harness/run` in workers, the gate and wrap. It's no pick. A background slow run then runs it once to completion, after the mutation run, under coverage and with its own fix rounds. Recon goes final without it, and EXISTING says `slow run pending`. When it lands, its lines join `gain/before.tsv`, a fix it made is already committed, and EXISTING and RECON.md give its result: passed, failed or fixed. Its evidence is in `.framer/recon/slow.md`. At wrap it reruns once if time allows, and otherwise the summary docs say `not run at wrap`.

| Class | Means | Strategy |
|---|---|---|
| none | no SUT tests, or none ran | default `risk` |
| thin | under 80% line overall, or under 70% on the risk modules | default `risk` |
| mature | at or over both (`MATURE_LINE`, `MATURE_RISK`) | pick, rec `gaps` |
| unknown | the coverage run was degraded, so no class was drawn | default `risk`, with a NOTE |

`risk` plans top down: the E2E happy path, then API and component tests
where the blast radius is biggest, steered by coverage gaps. `gaps` puts
the suite's surviving mutants and uncovered lines in the risk modules first,
as test beads at priority 1, each with a `Target:` line naming its file and
line. The numbers behind the class are on the `MATURITY:` line in
`.framer/recon/coverage.md`. `unknown` means coverage ran under nine tenths
of the tests the tests lane ran, or hit errors the rig caused. A NOTE line
gives the reason. Rerun the coverage lane, or judge from the numbers on
that line and say `strategy gaps` yourself.

### 4.3 Dictation

You walk the running SUT once, and that walk becomes the one E2E test. Its
entries rank first in the oracle, above the docs.

1. Once the build clock is running and the SUT is up, expect: `T+mm SUT is up at <url>. Say "dictate" to walk it.` You can say `dictate` earlier.
2. Open the URL in the host browser. In the VM, the rig prints the host port, guest port plus 10000 (8000 answers at 18000).
3. Say one step at a time: what you do and what you expect to see.
4. The rig reads each step back as an entry, with one question per gap (a missing value, a vague check, units, a skipped login). Answer each question.
5. Accept the read-back. The entry is stored tagged `[agreed]`.
6. If you move on with a question unsettled, the entry is stored with an `Open:` line. An `Open:` entry cannot back a test.
7. Say `done` at the end. The rig reads back the whole path, lists the open entries, and asks you to settle them.
8. The rig then creates bead `framer-e2e`, or the planner creates it from your entries.

A SUT that serves no HTTP gets no offer. You can still say `dictate` and walk
it from memory or the docs.

`./framer ports` lists every forward. `framer.sh url` adds
`FRAMER_PORT_OFFSET`, which `framer` sets to 10000 for every command in the VM.

### 4.4 Plan and approval

The planner turns your picks into a bead graph of 20 beads or fewer, and the
rig stops. No worker starts until you say `go`.

1. Expect the graph, the skipped beads, the reserve and a check line such as `ok: 11 nodes, 3 capability, 4 test, 2 reserve, 2 deferred, budget 840 lines. first test framer-e2e after 2 merges: framer-cap-entry, framer-cap-lifecycle`.
2. Expect: `T+mm Plan ready: <n> beads, <k> in reserve, budget <n> lines. go, or edit <what to change>?`
3. Read the skipped beads. Each opens with "Skipped." and says what, why and what it would take.
   A cut item with no oracle isn't skipped when the planner can run the code. It writes a `char` entry from a real run and keeps the test as characterization. It then asks you a plan question in `.framer/picks.md`, with a `Level:` line such as `e2e with a characterization oracle now (char-3), spec once you answer`. The build doesn't wait. Answer `current` if the recorded behavior is what you mean, or say what it should do. Either answer turns each test on that entry to spec. A merged one gets a small bead that re-routes its provenance.
4. Read the reserve. These are tests the cut left out, planned whole, ranked by stake and risk, each with an estimate in minutes. If the build runs out of planned work with time left, it pulls them in top first without asking (section 4.8). To reorder them, say `edit reserve: <id> first`.
5. Under `gaps`, the check line adds `strategy gaps, <n> of <m> targets cited`. The ranked targets are in `.framer/gaps.tsv`.
6. Read the budget. It's the diff lines you'll be shown or summarized for, at `LINE_BUDGET` (120) a bead unless a bead's `Budget:` line says otherwise.
7. Say `go` to start the build.
8. Or say `edit <what to change>`, such as `edit drop the admin tests`. The rig keeps your words in `.framer/plan-edits.md`, throws the unstarted graph away, and the planner builds it again. You get the new graph and the same question.
9. A question instead of a word gets an answer, then the question again. The clock keeps running.

After `go` the plan stands. To remove a bead then, `drop` it at the gate.
A filled pick is never changed.

The first bead to run is always `framer-cap-entry`, which copies the harness
template to `harness/`. The first test and every capability it waits on carry
priority 0, so they run first.

### 4.5 The gate

Main holds only software you understand. A test or capability whose
scripted checks all pass merges on its own and joins BUILD.md's read
queue. You read live any bead the checks stop. The gate takes one finished
bead at a time.

A test merges on its own when every check passes: its provenance block
and assertion floor, the strict expected-failure rules, its `[frank]`
tags, the brief against the red run (a break must change `sut/` when the
Proof names a SUT line), no change under `sut/` outside its test paths, the diff inside the Files line, a clean merge
from main and a green `harness/run`. A capability passes the same checks.
Its red run must break what its `Verify:` route checks, or `sut/` when its
Proof names a SUT line. The rig records `read_depth=auto` and logs the
brief and every passing check to `.framer/gate-log.md`. Expect `T+mm
auto-merged <id> <sha>, <suite result>. Queue: <n> unread.` A capability
says `auto-merged capability <id>`.

The gate stops a bead for your live read on any of these:

- a check that skips or warns, or a capability's failed red-run proof
- an orchestrator concern (the `concern` label)
- files outside the Files line
- a strict expected-failure test, which pins a real bug
- a characterization test in a high-risk area, unless a survivor bead's
  kill, value and duplicate checks all pass
- a spec test its oracle doesn't back
- a spec test whose oracle is unclear to the script
- a second rework of the same bead

The live read shows the reasons first, under `Stopped for you:`.

A bead whose branch adds, changes or deletes a path under `sut/` goes
back unread, a capability too (testFramer-6w8.23). Its tests belong under
`harness/<layer>/`, and the hand-back moves them to the system's own test
paths. The one exception is a system whose tests must build with it, such
as an sbt, Maven, Gradle or dotnet project. Recon names its test paths in
`run.env` as `SUT_TEST_PATHS`, and a test there passes.

The duplicate check sends back a test only when it's measured. A test that
runs no new line or branch, whose kills the kill check didn't measure,
merges with a `not measured` note in the gate log (.184).

A spec test's oracle is backed by its entry's words, by the pick you
answered when its Driver names one, by a merged fixture's manifest, or by a
`parser.error` or logging call its `Message:` line cites. One cited entry
that backs the test is enough. A number matches in any format, so
`1,048,576` backs 1048576. A property such as `f(str(n)) == n` is backed
by an entry whose Claim states that relation. A capability whose
files are all `cmp`-identical to `.framer/templates/` merges on its own, and
`gate-log.md` shows each file's cmp.

While workers run, read in your second terminal. Each finished bead prints
`T+mm brief ready: .framer/briefs/<id>.md`. The brief says what the test
proves and which expectation it cites, how it was shown to fail, the 5 to
10 lines that matter, and what the worker guessed. Between merges, read
`.framer/guide.md` and `.framer/questions.md` (4.9).

1. Expect, in this order: `T+mm <id> <title> unread <n>/<cap> depth <depth>`, the stop reasons, the oracle entries (for a capability, its Provides and Verify lines), the worker's evidence note, the brief check's lines, the diffstat, then what the depth shows.
2. The depth goes by bead type:

   | Bead | Depth | You see |
   |---|---|---|
   | capability, stopped | `full` | the whole diff |
   | test, stopped | `brief-lines` | the brief, then the code at its key lines |
   | test at priority 3, stopped | `brief` | the brief alone |
   | test whose brief failed the check | `full` | the check's lines, then the whole diff |

3. A `mismatch:` line means the brief claims a failure the red run didn't show. The gate then shows the whole diff. Read it, or `rework` the bead. One mismatch skips you: when the bead's Proof names a SUT line and the red run edited only the test, the gate sends it back on its own.
4. A `far over budget:` line means the diff is more than twice its budget. Consider `rework <cut it down>`.
5. Say `diff` for the whole diff of a test bead, or `lines` for the key lines of a `brief` bead.
6. Answer with one of these:
   - `accept`
   - `rework <why>`
   - `drop <why>`
   - `ask <question>`
A bead whose new tests lack the provenance block (`Driver:`, `Proves:`,
`Oracle:`, `Kind:`) or an assertion never reaches you. Nor does a test
whose only assertions are strings copied from the code that no doc,
expectation or pick names, since it pins wording. A script finds it and the
gate sends it back with one line: `T+mm <id> sent back: <n> tests lack
provenance or an assertion, or pin wording`.

7. On `accept`, the rig checks the paths against the bead's Files line, merges main into the worktree, runs `harness/run` there, and merges. A failure in any of these turns into `rework`.
8. Expect: `T+mm merged <id> <sha>, <suite result>. Ready now: <ids>`.
9. On `rework`, the bead goes back to a worker with your reason. The worker reuses the worktree.
10. On `drop`, the bead is deferred and the rig names the beads that now cannot start.
11. On `ask`, the rig answers from the diff and the bead, then asks again. The clock keeps running.

The bead's metadata keeps what you read as `read_depth`, next to
`read_seconds` and `read_lines`. An auto merge records `auto`.

**The read queue.** It never blocks a merge. BUILD.md's Read queue section
lists each auto-merged capability first, its Item starting `Capability:`,
then each auto-merged test, in merge order, Unread or Read. Each unread
capability also shows in a purple banner at the top of every page tab.
About a minute after its merge, the Ask panel's analyst explains it once.
The queue row, its note and the banner show that summary, and
`.framer/explain/<id>.md` keeps it. It costs one Ask question.

1. Say `read <id>` for a merged bead's gate view. A capability's leads with its summary. The view has its gate log entry, the brief, the key lines and the merge's diffstat. Say `diff` for the whole diff. The row turns Read.
2. Say `rework <id> <why>` to open a fix bead, `<id>-fix`, linked to the original. Main keeps the original until the fix merges. Nothing reverts.
3. A second rework of the same bead stops its fix bead for your live read.

**The hold.** While a priority 0 capability is still being written, the gate
holds other reads, so the second merge is the one the first test needs.
Expect: `T+mm waiting for <cap>, which the first test needs. <next> is next. Say "read <next>" to take it now.`
Say `read <id>` to take any bead out of order.

**Docs first.** After a merge the rig dispatches the next worker first,
and a docs agent catches BUILD.md, `guide.md` and `questions.md` up in the
background, within a minute. The gate shows the next bead meanwhile. Only
a merge the docs still miss after `DOCS_LAG` seconds (default 120) holds
the gate. Expect `T+mm docs first: <n> stale` then. `read <id>` waits for
the docs too.

### 4.6 Unread cap and workers

`WORKER_CAP`, default 3, bounds beads being written at once, and nothing
else holds a worker. The unread count shows capabilities being written or
awaiting your read. Since capabilities merge on their checks, it holds no
dispatch (testFramer-own.170).

1. Watch `unread <n>/<cap> workers <w>/<max>` on every message.
2. `cap 3` still sets `UNREAD_CAP`, which only the status line shows.

### 4.7 Blocked workers

A worker that cannot go on stops with a label and the rig handles it.

1. `needs-capability`: the rig finds or creates a capability bead, links it, and tells you in one line. You read the new bead at the gate like any other.
2. `needs-frank`: the rig asks you the worker's question. Answer it in the terminal, or in the question's answer box on the BUILD tab, which sends `answer <words>`. Your answer is stored as `[frank]` and the bead goes back to ready.

### 4.8 Clock checkpoints

Each checkpoint prints one line, such as `T+30 checkpoint fixtures (guess T+30)`,
plus what is done. Only the stop checkpoint changes what the rig does.

A build that runs out of planned work early pulls from the reserve, without
asking. Whenever a worker is free and no planned bead is ready, the rig takes
the top reserve bead that fits: T plus its estimate, `GATE_MINUTES` (5) for
your read and the merge, and `WRAP_BUFFER` (3) must come in under the stop.
That can happen at any point in the build. Expect a line such as
`pulled in API: refunds at T+45, estimate 9 min, 2 left` in the status
line and in BUILD.md's Reserve section, then a brief and a gate read like any
other test.

- Estimates start as the planner's guess. Once 2 test beads have merged, each is half the guess and half this run's median minutes per merged test bead. BUILD.md says which in one line.
- Say `hold` to stop pulling. Nothing else is pulled unless you name it.
- Say `hold survivors` to stop only the beads made from surviving mutants. Planned reserve beads still go.
- Say `resume` to undo either hold.
- A hold never ends the build early. While a planned reserve bead would fit, the build waits for `resume` or the stop.
- Say `pull <bead-id>` to make that reserve bead the next pull, even under hold. It still goes only if it fits before the stop.
- The status line and the viewer's bar show `reserve 2 left` while any wait.
- PRESENT.md lists each reserve bead as merged, started but not finished, or left in reserve with the reason, such as `at T+52 it needed 20 + 5 gate + 3 buffer = 28 min, 23 left before CHECK_STOP`.

| Checkpoint | T+ | The guess |
|---|---|---|
| standup | 15 | SUT up, or live layers abandoned. Ends recon in a late run. |
| fixtures | 30 | capabilities merged |
| e2e | 45 | the E2E test merged |
| api | 70 | API tests merged |
| stop | 75 | writing stops |

1. At a checkpoint, compare the line with your own sense of progress. Nothing else is required.
2. To move the stop, say `extend 10`.
3. At T+75, no new worker starts. Workers in flight finish and the gate drains the queue. Keep reading.
4. Unfinished beads are deferred with the note `not reached before writing stopped at T+<mm>`. A pulled reserve bead that hasn't merged is deferred first, as `started, not finished`. Its worktree stays, unmerged. It never merges half done.
5. Through wrap the status line moves at least once a minute, with the last step, the minutes since and the mutation after-run's count, so the viewer's bar never goes amber on a long step.
6. Before closing, the rig measures what the harness added into `.framer/gain.md`: coverage before (recon's baseline, 0% with no SUT tests), harness alone, both, and the gain overall and per risk module. Harness alone is the union of the trace's per-test coverage reports, so a CLI child counts, and a test with no report makes it a lower bound that gain.md names. With a mutation baseline it reruns the same mutants against the harness and adds the score before and after, for all mutants and for the meaningful ones. If its budget allows more, it runs further down the queue and reports those apart, since they have no before score. Both scores count only the mutants both phases ran, and gain.md says how many the after phase didn't reach. A harness test in a layer the mutation tool can't run, such as a hurl test beside Stryker4s, runs in no mutation run. gain.md names it under "Tests the mutation runs left out", each live mutant it reaches widens the after score into a range, and TRACE gives it no weak or redundant verdict. The after phase has its own budget, `MUTATION_AFTER_BUDGET`. After each merge the rig reruns, in the background, the mutants in the files the new tests reach, with the flake reruns and the kill trace, so wrap runs only what changed since the last merge. At wrap the rig also holds every harness test to the value bar, and PRESENT.md flags each test that only pins wording copied from the code. Branch coverage before and after follows when the runs measured branches.
7. It then writes `harness/TRACE.md`, which ships with the harness. Each test gets a row: its provenance block, plus Covers (lines and branches it runs), Reruns (passes over 3 runs) and Kills (sampled mutants it fails on, by id). A By mutant table names the tests that killed each mutant. Scripts measure those three. TRACE.md also rolls them up by module and by stake, and PRESENT.md shows both rollups.
8. Expect four lines at the end: beads closed, beads deferred, the result of `FRAMER_BEAD=main harness/run` on main, and the gain line. It points you at `PRESENT.md` in the viewer.

### 4.9 Summary docs

Read the run in three docs at the base of `.framer/`. Everything important
is in them, and other files only confirm.

| Doc | Appears | Then |
|---|---|---|
| `RECON.md` | when recon goes final, before the first pick | rendered again after each pick, record and merge, so it follows the run |
| `BUILD.md` | right after your `go` on the plan | rows change after each merge, rewritten with the gain at wrap |
| `PRESENT.md` | at wrap | none. It's your entry point for the dialogue |

1. Open the URL setup printed: `http://localhost:18888/.framer/viewer/` for a VM run, `http://localhost:8888/.framer/viewer/` with `--host`. The tabs redraw within 3 s of a change.
2. If the page doesn't load, run `./framer docs ~/repos/<dir>`. It restarts the server when it's down and prints the URL. The server outlives the Claude session.
3. Each doc opens with an at-a-glance table, 12 rows at most. Click a row to open its note, which adds themes, evidence and why it matters. A dotted underline is a term from the doc's Terms section. Hover it for the meaning.
4. A link opens the file in a side panel, at the line it names. The docs also read fine in VS Code's markdown preview, without diagrams.
5. RECON.md shows the maturity class and the mutation state. BUILD.md and PRESENT.md show what the harness added from `.framer/gain.md`: before, harness alone, after, the gain per risk module, and the mutation score before and after.
6. Another working repo's viewer on 8888 makes the server fail, with no URL. Set `FRAMER_DOCS_PORT` to another forwarded port, such as 9090, and run `./framer docs` again. The URL then reads 19090.
7. A bar under the tabs shows the stage and how close it is to done, such as `recon 6/10 lanes` or `build 3/8 merged, T+41 of 75`. It reads `.framer/progress.json`, which every status update rewrites. Hover it for the full status line.
8. An amber, striped bar that says `no update for <n> min` means no status update came in 3 minutes. Check the Claude session. It may be waiting on you or stuck.
9. During recon, before RECON.md exists, the RECON tab shows a draft under a Draft badge. It has a row per lane from the lane files and fills in as lanes finish. RECON.md replaces it within 3 s of being written.
10. The server tells the browser to cache nothing, so each run shows its own viewer. A tab that cached the viewer before this change may need one hard refresh (Ctrl+Shift+R).
11. You can answer on the page. RECON shows each open pick's brief with a button per option and a box for a longer answer. At approve, RECON and BUILD show `go` and `edit`, with each plan question, its level and an answer box above them. BUILD keeps an open plan question after `go`. BUILD shows `accept`, `rework`, `drop`, `ask`, `diff` and `lines` for the bead under live read, `read` for each other bead awaiting read, and `read` and `rework` on each Read queue row. A Say bar under them sends the other words in the table in 7.
12. BUILD also shows each needs-frank question with an answer box and a drop box, and a drop box for each bead awaiting read. In an early run your first page command starts the build clock, as a typed first message does.
13. If no inbox watcher runs, the page says so and the status line says `page deaf`. A command that stays sent for 30 s gets a note to type it in the terminal. The next alarm takes it in the build.
14. Each page command shows as sent, then seen when the session picks it up, then done with the session's reply. The same words typed in the terminal do the same thing. The page writes only `.framer/inbox.tsv`, and the server refuses a command without the viewer token, from another site, or outside the table. A gate answer from the page (`accept`, `rework`, `drop`, `diff`, `lines`, `ask`) carries the bead the page showed you. The server refuses one with no bead. The session refuses one whose bead isn't under read and replies `refused: <bead> isn't under read, <other> is`. Read the other bead and answer again. In run auto-scala-1 a bare `accept` merged a rework that came back 30 s after the read it answered. A typed answer names no bead, since it answers the question just above it in the terminal.
15. After each merge BUILD shows a change note: the test added, mutants its kill check killed and the module's coverage. A merge runs no coverage, so the module's coverage after reads not measured until wrap. From then on it's the wrap number, with every merge in it. Explore's map shows the same notes.

**Ask panel.** Ask the run's analyst Claude about any view. It answers
beside the view in about 15 to 40 s, and it can change nothing but by
filing a bead you click for.

1. Click **Ask** in the bar for the view on screen: an Explore map, group, file, branch tree, line or test, or a stake. The **Ask** button on a RECON, BUILD or PRESENT row, or on a mutant in the file view, asks about that row or mutant.
2. Type the question and press **Ask**, or Ctrl+Enter. The panel says which view it came from and what context went with it, such as `file sut/pkg/orders.py, line 2` with its lines, mutants and their classes and killers, the tests that run it and coverage before and after.
3. The answer streams in as plain text, with the tool it's using above it. Under it are its id, cost, seconds and tokens. The panel's head shows the run's running total.
4. An answer may end in proposals: write a test that kills a mutant, drop a test, or reclass a mutant. Each has a **File** button. A click sends `propose ...` to the session, as a page command, and the session files the bead with `framer.sh propose`. A test proposal on a survivor becomes a test bead that dispatch takes, and Explore and BUILD's change notes show it once it merges. Any other proposal becomes a bead labelled `ask` for you to act on.
5. The first question starts the analyst, which adds 5 to 10 s. One question runs at a time.
6. The analyst runs Sonnet (`FRAMER_ASK_MODEL`) with the login the session uses. An answer stops at 120 s (`FRAMER_ASK_SECONDS`) or 6000 output tokens (`FRAMER_ASK_TOKENS`). The run stops taking questions at $5 (`FRAMER_ASK_BUDGET`). Set these before the viewer starts.
7. Each question's tokens and cost go to `.framer/logs/ask.log`, one line each.

### Guide and likely questions

After every merge a script updates BUILD.md's tables, the read queue and
the merge timeline within seconds. A docs agent then rewrites
`.framer/guide.md` and `.framer/questions.md` and BUILD's prose in the
background, while the next workers run and the gate reads on. Several
merges waiting share one pass, so the prose trails by about two minutes at
most and never holds a read. In run 8 this step ran in line and held each
next read 25 to 30 s. In run 9 a full rewrite at wrap ran 10 minutes past
the stop. Wrap now renders tables by script and gives the prose a fixed
budget. Read the docs between gate reads. They're what you present and
defend from in the dialogue after the build.

1. The guide has the architecture in a paragraph, a layer map, what each capability provides, how to run the harness, how to add a test, and known gaps and deliberate skips.
2. The questions file has probes an interviewer would make (why this oracle, what isn't covered, failure modes, how to extend), each with a short answer pointing at code.
3. A line tagged `[claude]` is the rig's claim with no file behind it. Check it before you repeat it.

### 4.10 Models

The session runs Opus 5.5 at medium effort, pinned in `.claude/settings.json`.
The reading lanes, docs, planner and workers run Opus at low effort. The
standup, tests and coverage lanes, the mutation run and the slow run use Sonnet 5.5 at medium. The launch line
carries `--fallback-model sonnet` for an overload or outage. See
[models.md](decisions/models.md) for the measurements, and section 6 for a day
without Opus.

## 5. Where things live

Everything sits in the working repo. `main` is always checked out at the root
and holds only code the gate merged: tests that passed every check, and
beads you accepted.

| Path | What |
|---|---|
| `sut/` | the SUT snapshot, tagged `sut-import`. Never edited. |
| `harness/` | the deliverable. `harness/run [layer ...]` runs it. A SUT it starts takes a port from `harness/run --free-port`, so recon's stand-up never blocks it. |
| `.framer/report.md` | the one-screen recon report |
| `.framer/recon/hotspots.tsv` | code files ranked by git history |
| `.framer/picks.md` | each determination and your pick |
| `.framer/stakes.md` | your stakes, any time |
| `.framer/expectations.md` | the oracle, append only |
| `.framer/plan-edits.md` | your edits at the approval pause |
| `.framer/briefs/<id>.md` | each bead's one-screen brief |
| `.framer/gate-log.md` | every gate event: auto and live merges with their checks and briefs, stops, reads, reworks |
| `.framer/RECON.md` | the recon summary, from recon final on |
| `.framer/BUILD.md` | the build summary, updated after each merge, final at wrap |
| `.framer/PRESENT.md` | the entry point for the dialogue, written at wrap |
| `.framer/viewer/` | the doc viewer the URL serves |
| `.framer/guide.md` | the harness guide, rewritten after each merge |
| `.framer/questions.md` | likely questions with short answers |
| `.framer/status` | one status line, rewritten each step |
| `.framer/run.env` | clock and cap, last value wins |
| `.framer/recon/<lane>.md` | each lane's evidence |
| `.framer/recon/mutation.md` | the background mutation run |
| `.framer/recon/slow.md` | the background slow run, one run of each slow test |
| `.framer/gain/` | per-file coverage and mutant TSVs, before and after |
| `.framer/gain.md` | what the harness added, written at wrap |
| `.framer/gaps.tsv` | ranked gaps in the risk modules |
| `.framer/wt/<bead-id>/` | worker worktrees, on branch `bead/<id>`. Each tests its own `sut/` with main's deps |
| `.framer/logs/` | process logs, SUT data, trial output and every test run's full log |
| `.framer/sut-claude/MOVED` | SUT `.claude` dirs moved out of `sut/` |
| `.beads/` | the bead database |

Every test run the worker, the gate and wrap make keeps its full output in
`.framer/logs/`, named by bead and kind: `<id>-red.log` (the planted
break), `<id>-green.log` (the worker's passing runs), `<id>-gate.log` (the
gate's suite run before merge) and `wrap-suite.log`. A rerun writes
`<id>-gate.2.log` and on, so no log is overwritten, and nothing deletes them
during the run. Logs sit under the root, so they outlive a merged bead's
worktree. A failure message the gate or a worker quotes cites its log as
`<path>:<line>`. BUILD.md links each merged bead's red and gate logs.

The rig commits `.framer/` as `framer: record <stage>` after recon, stakes,
picks, plan, approve, each guide rewrite and wrap. Never start `claude` inside `sut/`. From there the
SUT's own hooks and instructions apply and the rig's settings don't.

## 6. Recovery

Every stage is safe to rerun, so a restart lands where the last session died.
If the VM fails, rerun on the host. If the rig fails, use Plan B.

**A killed session.** Start the same launch line again in the working dir.
In the VM, open a shell there first with `./framer ssh ~/repos/<dir>`.

```
claude --dangerously-skip-permissions --fallback-model sonnet /framer-start-early
claude --dangerously-skip-permissions --fallback-model sonnet /framer-start-late
```

Either line works. The late line on an early run that hasn't started the
build clock keeps early mode and asks whether the build has started. Neither
resets state, and `RUN_START` and `BUILD_START` keep their first values. Subagents die with the session, so the
rig reruns any lane without `STATUS: done` and restarts a worker for each
claimed bead not awaiting read. A bead already merged gets its close steps.

**The VM fails.** Rerun on the host with a new working dir. Work done in the
VM stays on the VM's disk.

```
./framer --host ~/repos/<new dir> github.com/<owner>/<repo> --go late
```

**Opus is out for the day.** Start the session on Sonnet and force every
agent onto it. Expect miscounted routes on the surface lane and fewer docs
entries (about 17 against 22).

```
CLAUDE_CODE_SUBAGENT_MODEL=sonnet CLAUDE_CODE_SUBAGENT_MODEL_FORCE=1 claude --dangerously-skip-permissions --model sonnet /framer-start-late
```

**The rig fails.** Open [PLAN_B.md](../PLAN_B.md) and follow "Start here". It
needs Claude Code, git and that file, and no beads, skills or VM. You keep
the clock and merge each branch yourself. It works in an empty dir or in a
working repo setup already built.

## 7. Reference

### Commands

| Command | Does |
|---|---|
| `./framer <dir> <SUT> --go early\|late` | set up in the VM and start the run |
| `./framer --host <dir> <SUT> --go early\|late` | same, on the host |
| `./framer <dir> <SUT>` | set up only, print the launch lines |
| `./framer <dir> <SUT> --go early --unclocked` | the same, with no 90-minute clock (section 3) |
| `./framer up` / `down` | boot or stop the VM |
| `./framer status` | VM state, Claude login, memory, disk |
| `./framer ports` | guest port to host address |
| `./framer login` | sign Claude in inside the VM |
| `./framer ssh [dir]` | shell in the VM, in the working dir |
| `./framer code [dir]` | open the working dir in VS Code, over Remote-SSH (section 8) |
| `./framer docs [dir]` | print the doc viewer's URL, and restart its server if it's down |
| `./framer clean [name ...]` | list the VM's old working repos and copies by size. With names, remove only those |
| `./framer pr [--dry-run] <dir>` | open a PR with the run's tests on the SUT's GitHub repo, from your fork and with your gh login. It refuses a FAILED hand-back and opens nothing until you type `yes`. `--dry-run` prints the commands and the PR's text |
| `./framer checkpoint list` | the VM's checkpoints, with point, run clock and note |
| `./framer replay <env> --from <ck> --stage <stage>` | replay one stage from a checkpoint and check its expectations |
| `./prewarm.sh` | fill the VM caches |
| `./preflight.sh [--full] [dir]` | check the machine |

`FRAMER_SKIP_PREFLIGHT=1` skips the checks inside setup, in the VM too.
`framer` passes it and every `PREFLIGHT_*` setting to setup in the VM.
`FRAMER_DOCS_PORT` moves the doc server off 8888.

Preflight warns under 20 GB free and refuses setup under 10 GB
(`PREFLIGHT_WARN_DISK_GB`, `PREFLIGHT_MIN_DISK_GB`). Either line names the 3
biggest working repos beside the new one. Run 11's VM reached 95% disk.
`./framer clean` lists each folder under `~/repos` in the VM, and each other
home folder but the rig, with its size and age, biggest first. Pass the names
as listed, such as `./framer clean repos/r10-181 r11c`, to remove those. It
removes nothing you don't name, and refuses the whole call when a name isn't
listed or a process works inside one.

### Checkpoints and replays

A replay proves a fix on real run state in minutes, with no Claude and no
full run. Runs 7 to 11 each cost about $30 and 90 minutes, and most of
their breaks were in coverage, mutation and TRACE at stage boundaries.

A checkpoint is a working repo frozen at a stage boundary, under
`~/checkpoints/<env>/<name>` in the VM. Run 11's is about 37 MB. Its point
names the boundary, such as `merge-10-pending` (main at merge 10, that job
not run yet) or `after-wrap`. `./framer checkpoint save <env> <name> <repo>
--point <p> --t <min>` makes one, and `derive <env> <from> <name>
--at-merge <k>` rewinds one to merge k. `drop` removes one.

`./framer replay wce --from r11-m10 --stage merge-job` copies this rig into
the VM, restores the checkpoint into `~/replays`, runs that stage with this
rig's scripts and checks each row of `replay/wce/expect.tsv` for the point
the stage leaves. The stages are `none`, `merge-job`, `wrap-mutation`,
`gain`, `trace` and `wrap-measure`. `--subsystem` narrows the checks. The
report is `.framer/replay-report.md` in the replay folder. A restore
rewrites the old repo path in every text file and link, so the copy never
imports the original SUT, and moves the run clock to the checkpoint's time.

To prove a fix, roll forward from the earliest stage it changes, and
reuse what it doesn't change [frank 2026-12-07]. Say stages 1 to 5, and a
fix in stage 2. If stage 3 doesn't depend on stage 2, keep stage 3's
output and regenerate stage 4's checkpoint from stage 2's new output. If
stage 3 does depend on it, regenerate 2 through 4. Each regenerated
checkpoint then proves the next fix. A full run is only for what no
checkpoint can reach. A mutation fix, for one, leaves the workers' merged
code alone, so a roll-forward reuses a run's merges in order and
regenerates only the mutation state.

Don't run two replays at once, or a replay during a run in the VM. Each
replay copies the rig in, which swaps out the scripts a running one uses.

### What you say in the session

Say these in the terminal or send them from the viewer page (4.9). A page
command lands in `.framer/inbox.tsv`, and the run's desk (`framer.sh desk`) picks
it up within 2 s. A gate word from the page names its bead, and the
session refuses it when that bead isn't under read (4.9 item 14).

| Say | Effect |
|---|---|
| `ok`, `rec`, or an option | answers the pick shown |
| `dictate` | starts the walkthrough |
| `go` | approves the plan, starts the build |
| `edit <what>` | sends the plan back to the planner |
| `diff`, `lines` | the whole diff or the key lines at the gate |
| `done` | ends the walkthrough |
| `accept`, `rework <why>`, `drop <why>`, `ask <q>` | answers the gate |
| `read <id>` | gates that bead now, or shows a merged bead's gate view and marks it read |
| `rework <id> <why>` | after a merge, opens a fix bead linked to that bead |
| `cap <n>` | sets `UNREAD_CAP` |
| `extend <n>` | moves `CHECK_STOP` by n minutes |
| `stop at T+<n>`, `stop now` | ends the build early: nothing new starts, work already started merges until T+n, then wrap. `BUILD_START` never moves |
| `clock started HH:MM` | corrects `BUILD_START` |
| `hold` | stops pulling reserve beads |
| `hold survivors` | stops survivor beads, planned reserve beads still go |
| `resume` | undoes `hold` or `hold survivors` |
| `pull <bead-id>` | pulls that reserve bead next |
| `answer <words>` | answers a needs-frank bead's question |
| `propose <kind> <what> <why>` | files a bead for an Ask panel proposal: kind test, drop or reclass |
| `block <id> <words>` | answers a block on the strip at the top of every tab: retry, skip, restart, or words for the steward |
| `say <words>` | tells the run something in plain words, from the Tell the run box. The steward acts on it and replies on the page |
| `handback` | the Hand back button on PRESENT at wrap or done. Puts the tests in the project's own layout in a clone at the tested commit, runs their test command there, and writes `.framer/handback/` with a patch, a bundle and `SUMMARY.md`. `./framer pr <dir>` opens the PR from the host |

### run.env keys

Each change appends a line, and the last value wins.

| Key | Default | Means |
|---|---|---|
| `BUILD_MINUTES` | 90 | length of the build |
| `UNREAD_CAP` | 2 | shown on the status line, holds nothing since .170 |
| `CHECK_STANDUP` | 15 | stand-up checkpoint, ends late recon |
| `CHECK_FIXTURES` | 30 | capabilities checkpoint |
| `CHECK_E2E` | 45 | E2E checkpoint |
| `CHECK_API` | 70 | API checkpoint |
| `CHECK_STOP` | 75 | writing stops |
| `RESEARCH_MINUTES` | 10 | cap on one tool research run |
| `LINE_BUDGET` | 120 | diff lines a bead should stay under |
| `MATURE_LINE` | 80 | line coverage percent for a mature suite |
| `MATURE_RISK` | 70 | the same, on the risk modules |
| `MUTATION_BUDGET` | 10 | minutes of mutant runs, sized from the first batch |
| `MUTATION_MINUTES` | 14 | the mutation run's hard stop, from `RUN_START` |
| `MUTATION_AFTER_BUDGET` | 15 | minutes of mutant runs in wrap's after phase, which ends 3 minutes before the build does |
| `SLOW_TEST_SECONDS` | 60 | a SUT test slower than this leaves the fast runs and runs once in the background |
| `GATE_MINUTES` | 5 | your read and the merge, in a reserve pull's sum |
| `WRAP_BUFFER` | 3 | slack a reserve pull keeps before the stop |
| `WORKER_CAP` | 3 | beads being written at once |
| `MODE` | | `early` or `late`, from the entry skill |
| `RUN_START` | | epoch of the first launch |
| `BUILD_START` | | epoch the build clock started |
| `PLAN_GO` | | epoch you said `go` |
| `RESERVE_HOLD` | | T+ minute you said `hold`, cleared by `resume` |
| `SURVIVOR_HOLD` | | T+ minute you said `hold survivors`, cleared by `resume` |
| `PULL_NEXT` | | the reserve bead you named with `pull` |
| `UNATTENDED` | | `1` from an entry skill started with `unattended` |
| `CLOCK` | | `unclocked` from `--unclocked` or `framer.sh unclock` |

An unclocked run appends `skills/framer-run/unclocked.env`, which sets these.

| Key | Clocked | Unclocked | Why |
|---|---|---|---|
| `CHECK_STANDUP` | 15 | 30 | late recon's end, and recon mutation's cap once the build starts |
| `CHECK_FIXTURES` | 30 | 90 | checkpoint |
| `CHECK_E2E` | 45 | 150 | checkpoint |
| `CHECK_API` | 70 | 240 | checkpoint |
| `CHECK_STOP` | 75 | 360 | a backstop, since the build ends when its work runs out |
| `WRAP_MINUTES` | 10 | 240 | wrap ends by T+600 at the latest |
| `BUILD_MINUTES` | 90 | 600 | covers build and wrap, for the slow rerun and the after phase |
| `RESEARCH_MINUTES` | 10 | 30 | one tool research run |
| `MUTATION_SCOPE` | risk | all | every source file under `sut/`, less tests, docs and examples |
| `MUTATION_MINUTES` | 14 | 240 | recon mutation's stop, from `RUN_START` |
| `MUTATION_BUDGET` | 10 | 240 | recon mutation's minutes of mutants |
| `MUTATION_INC_BUDGET` | 5 | 30 | each merge's mutation job |
| `MUTATION_AFTER_BUDGET` | 15 | 120 | wrap's mutation run |
| `MUTATION_WRAP_LOCK_WAIT` | 120 | 900 | seconds wrap waits for a merge job to let go |
| `KILL_MATRIX_SECONDS` | 120 | 600 | each merge job's kill matrix |
| `KILL_INC_SECONDS` | 60 | 300 | each merge job's kill trace |
| `KILL_CHECK_SECONDS` | 150 | 300 | the gate's kill check, under a Bash call's 10 minutes |
| `TRACE_COVER_SECONDS` | 180 | 3600 | cap on wrap's per-test covers |
| `TRACE_KILL_SECONDS` | 240 | 5400 | cap on wrap's kill trace |
| `TRACE_KILL_REUSE_SECONDS` | 60 | 1800 | a kill trace rerun by hand with `--reuse` |
| `WRAP_DOCS_SECONDS` | 240 | 1800 | wrap's docs pass |
| `FRAMER_PULSE_CAP` | 3600 | 18000 | seconds the wrap pulse runs |

### Bead labels and IDs

| Label | Means |
|---|---|
| `capability` | shared setup, under `harness/support/` |
| `test` | a test bead |
| `layer:<layer>` | `e2e`, `api`, `component` or `unit` |
| `awaiting-read` | finished, waiting for the gate |
| `rework` | sent back, latest `[frank]` note says why |
| `needs-capability` | blocked on missing setup |
| `needs-frank` | blocked on a question for you |
| `reserve` | a test the cut left out, ready to pull |
| `pulled` | a reserve bead the build pulled in |
| `concern` | the orchestrator doubts it, so the gate takes it live |

The run epic is `framer-run`. Capabilities are `framer-cap-<name>`, the
dictated test is `framer-e2e`, and other tests are `framer-<layer>-<slug>`.
`bd list --status in_progress --label awaiting-read` shows the gate queue from
the second terminal. `bash .claude/skills/framer-gate/gate-log.sh queue
--framer .framer` shows the read queue.

## 8. Editing in VS Code

`./framer code ~/repos/<dir>` opens a VM working repo in VS Code on the host.
The editor's server, its extensions, the language servers, terminals and tasks
all run in the VM over Remote-SSH. No folder is shared between the VM and the
host, so SUT files never reach host tools.

```
./framer code ~/repos/<dir>   # the working repo
./framer code                 # the VM user's home
```

It boots the VM if it's down and refuses a dir that doesn't exist in the VM.
Open the working repo root, never `sut/`. VS Code reads `.vscode/` only at the
folder you open, so the SUT's own `sut/.vscode/` stays inert.

### One-time setup

1. **Remote-SSH on the host.** It was installed on 2026-11-29 with
   `code --install-extension ms-vscode-remote.remote-ssh`, which also brought
   Remote - SSH: Editing and Remote Explorer. The host's extensions live in
   `~/.vscode/extensions` and aren't managed by Nix, so that command works. If
   VS Code ever moves to home-manager with fixed extensions, add
   `vscode-extensions.ms-vscode-remote.remote-ssh` to its `extensions` list.
   `[claude] unverified`, nobody has run the home-manager route.
2. **SSH settings.** `framer code` writes `~/.ssh/framer_config` on every run,
   with host `framer-vm`, port 2222, the rig's key, no agent and no host key
   records. It needs one line at the top of `~/.ssh/config`:
   `Include ~/.ssh/framer_config`. On 2026-11-29 there was no `~/.ssh/config`,
   so framer created it with that line alone. If the file exists without the
   line, framer changes nothing, prints the line, and exits 1.
3. **Pre-warm.** `./prewarm.sh` puts the VS Code server matching the host's
   VS Code in the VM, plus the extensions in `vm/vscode-extensions`
   (`ms-python.python`, which brings Pylance and debugpy). Its offline stage
   starts that server with the network off. **A VS Code update on the host
   changes the commit, so run `./prewarm.sh` again after one.** `framer code`
   warns when the VM has no server for the host's VS Code. Remote-SSH then
   downloads one, which needs the VM's network.

### Python

The Python extension finds the working repo's interpreter by itself. Devbox
makes `.venv` at the working repo root, and the extension picks up a `.venv`
in the folder you open. If it asks, choose
`/home/framer/repos/<dir>/.venv/bin/python`. That interpreter comes from the
devbox profile, so it works without `devbox shell`. The integrated terminal is
a plain VM shell. Type `devbox shell` there for the full environment.

Checked on 2026-11-29 against `~/repos/test-procrastinate` in the VM:

- The venv's Python 3.15.2 imported `procrastinate` from `sut/`.
- Jedi's server, from the Python extension, started in 0.7 s.
- It resolved `procrastinate` to `sut/procrastinate/__init__.py`.
- Pylance refused to start outside VS Code, as its license requires.

Pylance in a real window is part of the check below.

### Workspace trust

A new folder opens with "Do you trust the authors of the files in this
folder?". VS Code 1.119 offers Manage, Cancel and Yes. Cancel opens the folder
untrusted, in Restricted Mode: no tasks, no debugging, and Python and git
features limited. VS Code remembers the answer per folder, so a folder you
trusted before opens with no question.

Trusting a folder runs its run-on-open tasks at once, with no second prompt.
Frank checked this on 2026-12-02 with `~/trust-canary`, and accepts it: trust
is a deliberate call [frank]. Tasks run in the VM. Trust the working repo,
since you need those features. Never open `sut/` as the folder, so the SUT's
own `.vscode/` stays inert.

### Check it in the GUI

This is the acceptance check for bead `testFramer-own.85`. The CLI and SSH
parts were checked. Only these steps need a person. Run them from
`~/repos/testFramer`.

1. Run `./framer code ~/repos/test-procrastinate`.
2. Expect a window titled `[SSH: framer-vm]` with no password prompt. If it
   asks for the remote platform, pick Linux.
3. Expect the trust question on a first visit, and choose Yes. A folder
   trusted before opens with no question.
4. Open `harness/component/test_retry.py`. Hover `procrastinate` on an import
   line and expect its docs, which shows Pylance is running.
5. Check the interpreter in the status bar reads `.venv`.
6. Close the window.
7. Run `./framer code ~/trust-canary`. Its `.vscode/tasks.json` asks to run
   `date > ~/trust-canary/RAN` when the folder opens.
8. Choose Cancel. The folder opens in Restricted Mode.
9. In a terminal, `./framer ssh` then `ls ~/trust-canary`. Expect no `RAN`.
10. In the window, choose Manage on the Restricted Mode banner and trust the
    folder.
11. `ls ~/trust-canary` again. Expect `RAN`, since trust runs the task with
    no second prompt. Remove it with `rm ~/trust-canary/RAN`.
12. Network-off check: `./framer ssh`, then
    `bash testFramer/lib/prewarm.sh offline-rules eth0 | sudo nft -f -`.
    Open a new window with step 1 and expect it to connect.
    Lift the block with `sudo nft delete table inet framer_offline`.
13. `ls ~/.vscode-server/cli/servers` in the VM. Expect one
    `Stable-<commit>` folder only, so nothing new was fetched.

Frank ran these steps on 2026-12-02 with VS Code 1.119.

### What crosses the boundary

Remote-SSH keeps SUT files off the host, but the VS Code window is a channel
from the VM to the host. Code in the VM can write extensions into
`~/.vscode-server/extensions`. Those run when a window connects. I think such
an extension can then try each of these on the host, through the window:

- read the host clipboard
- open a URL, after a prompt
- ask for a GitHub sign-in, after a prompt
- forward a VM port to host 127.0.0.1

Auto port forwarding is on by default. Turn it off in the host's user
settings with `"remote.autoForwardPorts": false` if you don't want it. Close
VS Code windows on the VM when you aren't reading code.
