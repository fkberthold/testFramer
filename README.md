# testFramer

testFramer has Claude agents build a test harness for an unfamiliar repo in
one 90-minute run. It tests what the project's own documents say the code
must do. Then it measures the result by more than line coverage.

**[Take the guided tour of the demo](https://fkberthold.github.io/testFramer/?tour=1)**,
or open [the demo report](https://fkberthold.github.io/testFramer/) on its own. It's a
static export of one run.

## Line coverage is a weak signal

A test can run a line without checking what that line decides. So a suite
can show high line coverage and still miss real bugs.

testFramer finds what to test in the project's documentation and requirements:

- docstrings and the changelog
- closed issues and pull requests
- documented formulas and closed forms
- Excel's functions for the same math
- round trips, such as price to yield and back

It measures the result in ways a line count can't:

- **Branches taken:** each way through an `if` or a loop.
- **Mutants killed:** a mutant is a small planted bug, like `<` for `<=`.
- **Decisions checked on purpose:** see below.

To check a decision, the rig forces its outcome the other way and reruns the
tests. The decision counts as checked on purpose when an assert, a raises
check or a doctest's expected output fails. A crash alone doesn't count. So
even a project whose line coverage looks good can show a measurable gain.

## The demo: bond_pricing

[bond_pricing](https://github.com/jrvarma/bond_pricing) is a Python library
for bond prices, yields, durations, annuities, NPV and IRR. The run tested
release 1.0.1. Its 29 doctests were the starting suite. Nothing in the
project runs them: it has no test config, no CI and no test runner.

One clocked 90-minute run moved every measure. Branches moved about twice as
far as lines.

| Measure | Doctests (before) | With the harness (after) | Change |
|---|---|---|---|
| Lines run | 76.1% (373 of 490) | 93.3% (457) | +17.1 points |
| Branches taken | 42.9% (54 of 126) | 78.6% (99) | +35.7 points |
| Meaningful mutants killed | 63.7% (349 of 548) | 83.9% (460) | +20.2 points |
| Decisions checked on purpose | 48.9% (68 of 139 reached) | 63.9% (99 of 155 reached) | +15.0 points |

A meaningful mutant changes a boundary, a logic operator, a negation, a
return value or arithmetic. Over all 1,930 scored mutants, kills went from
71.5% to 85.2%. One module, `no_scipy_workarounds.py`, had no test before.
The harness killed 120 of its 145 scored mutants.

The run also pinned 8 real bugs on main, with 9 strict expected-failure
tests. Each fails today, as marked, so the suite stays green. It turns red
the day the bug is fixed.

| Where | What's wrong |
|---|---|
| `irr` | Returns a number that isn't a root. For -80, 0, 0, 0, 0, 0, 36 it gives 10.0%. The IRR is -12.46% |
| `annuity_rate` | Ignores the future value. Excel's RATE(10, -100, 0, 1593.74) is 10% |
| `annuity_instalment_breakup` | Ignores the future value and the balloon payment |
| `annuity_instalment`, `annuity_periods` | `pv or 1` turns a loan of 0 into a loan of 1. Excel's PMT and NPER give 0 |
| `annuity_periods` | At a rate of 0, ignores the terminal payment |
| `bond_duration` | At a yield of 0, returns nan, not the cash-weighted mean time |
| `pvaf` | Cancels for yields between 0 and 1e-6, so a bond's price loses its coupons |
| `duration` | Rejects a plain list of cash flows, which its docstring allows |

## How a run works

`framer` copies the SUT into a fresh working repo in the VM and starts a
Claude session there. One skill runs the stages in order. The
[user manual](docs/manual.md) covers each stage.

The screenshots come from the demo run's checkpoints, served by its own
viewer.

### 1. Recon

Ten recon lanes read the repo in parallel: its tests, coverage, docs, git
history, tools and riskiest code. A mutation run starts beside them. Recon
ends in a one-screen report and a few questions.

![Recon's summary for bond_pricing, with the status bar on top](docs/screenshots/01-recon.png)

The history lane reads the fix commits, and the issues and pull requests
they name. A fix names a behavior that once broke, so it becomes a test
target with the issue as its oracle. An open bug report becomes a test
that fails until the project fixes it. `framer` fetches the issues on the
host with your `gh` login, so no token enters the VM.

![From history on a JavaScript run: 6 fix commits, each with its issue or pull request](docs/screenshots/09-history.png)

The tests lane writes down how the project writes its own tests: its
framework, file names, helpers, linter and the command its CI runs. Workers
write in that style from the start.

### 2. Picks

Each open question becomes a pick. It gives the doc's words, the code, what
each option means for a user and a recommendation. Here the code turns a
loan of 0 into a loan of 1, and Excel says the payment is 0.

![A pick: the question, its options, the answer and the case for it](docs/screenshots/02-pick.png)

### 3. Plan

A planner turns the picks into a graph of beads (tasks). Each bead is one
test file or one capability, such as a layer's test runner. Nothing runs
until `go`.

![The plan at approval: 16 planned beads, 2 in reserve, 1 skipped](docs/screenshots/03-plan.png)

### 4. Build and the gate

Workers write tests in parallel, each in its own git worktree. Each worker
plants a break in the code and shows its test fails on it. The gate merges a
bead only when that red run and every scripted check pass. One check lays
the new tests at their home in a copy of the project and runs the project's
own linter and test command there. Another refuses any change under the
project's own files. A bead the checks
stop waits for a person's live read. A capability that merged on its checks
waits in a read queue, with a summary of what it provides.

![Minute 41: 2 of 6 workers busy, 3 capabilities in the read queue](docs/screenshots/04-build.png)

![Seen failing: each bead's planted break and the failure it caused](docs/screenshots/05-gate.png)

### 5. Wrap, report and export

At T+75 no new worker starts. The gate drains its queue, and wrap measures
before and after. Explore then shows every file, test and mutant. A static
export of these pages is the demo report.

![Explore, no_scipy_workarounds.py: line 60 ran in no test before and in 8 after, which kill its 3 mutants](docs/screenshots/06-explore-file.png)

![A test's page: why it exists, what it proves, its oracle and the mutants it kills](docs/screenshots/07-explore-test.png)

![Checked decisions in one function: what failed when each was forced the other way](docs/screenshots/08-checked.png)

## The person's seat

One person directs a run from the viewer page. They write stakes (what
matters most), answer picks, approve the plan and read what the gate stops.
Each answer is a button or a short word. The pages call that person "the
user".

In the demo an agent sat in that seat. A driver agent sent every pick, the
`go` and every gate answer from the page. That came to 5 picks, 13 accepts,
3 reworks, 4 reads and 10 answers to worker questions. It took the rig's
recommendation on every pick. A coordinating agent drafted the four stakes from the user's stakes
for an earlier run, and the user didn't change them.

The user made three calls about the run itself:

- the doctests are the starting suite
- ISDA day counts are in scope
- a clocked 90-minute run

So the person's seat can be automated too.

## Answering from the page

Everything the run needs from the user shows on the page, and every answer
goes in from there. A small desk process takes each answer within seconds,
whether or not the orchestrator agent is busy. It records picks and answers
on its own, approves the plan, holds the reserve, and stops the build at a
set time. Words that need judgment, typed in the "Tell the run" box, go to a
steward: a second agent that reads the run, acts through a short list of rig
commands and replies on the page.

![Asked what bugs the run found, the steward names two, with the file and line of each](docs/screenshots/11-steward.png)

When something is stuck, the page says so on every tab, with a button for
each way out. A dead session, a job that died, a failed measure or a
worker's question each becomes one of these. Restart brings a dead session
back at the stage it reached.

![A stuck session on the page: restart, skip, or tell the run what to do](docs/screenshots/10-block.png)

After each merge a watch checks that every measure saw the new tests. A gap
it knows, such as a copy missing a test package, it repairs by script and
measures again. Otherwise the page names what it tried, and the report says
why the number is missing instead of printing a bare "not measured".

## Handing the tests back

A run's tests are meant to land in the project's own repo. Hand-back clones
the project at the tested commit, moves each test to its home, adds the test
packages it needs as dev dependencies, and runs the project's own test
command. The old tests must give the same result, and the new ones must
pass. It then writes a patch, a git bundle and a summary of each test's
source. `./framer pr <working dir>` opens a pull request from your fork,
only after you type yes with the target repo named.

## The sandbox

Every SUT runs in a NixOS VM, never on the host. Agents run with
`--dangerously-skip-permissions`, so a SUT's scripts run without a prompt.
The VM keeps them off the host's loopback services and the LAN. Its port
forwards bind 127.0.0.1 only. The rig goes in as a copy, and the VM has its
own Claude login, so no host token goes in.

The demo's SUT, its tests and every mutation run ran in the VM. A `--host`
flag exists for a machine with no VM, and it gives up that boundary. See
[docs/decisions/sandbox.md](docs/decisions/sandbox.md).

## Requirements

- Linux x86_64 with KVM
- nix with flakes
- devbox
- Claude Code, signed in
- bd (beads), git, Docker, curl and jq
- about 50 GB of disk for the VM image

## Quick start

```
git clone https://github.com/fkberthold/testFramer && cd testFramer
```

A fresh clone needs its own VM key. Make one, then put the `.pub` line in
`vm/flake.nix` in place of the `framer-vm` key under
`openssh.authorizedKeys.keys`.

```
mkdir -p vm/.ssh && ssh-keygen -t ed25519 -N '' -C framer-vm -f vm/.ssh/id_ed25519
```

Prewarm the VM once, sign Claude in there, then start a run:

```
./prewarm.sh --sut github.com/<owner>/<repo>
./framer login
./framer ~/repos/<dir> github.com/<owner>/<repo> --go early
```

Open `http://localhost:18888/.framer/viewer/` to watch and answer. Without
`--go`, setup stops and prints the launch lines.

To run headless and answer only from the page, set up without `--go`,
then start the supervised session in the working dir:

```
./framer ~/repos/<dir> github.com/<owner>/<repo>
./framer ssh ~/repos/<dir>
bash .claude/skills/framer-run/framer.sh session start early
```

`session status`, `session restart` and `session stop` manage it, and its
output goes to `.framer/logs/session.jsonl`. If the session dies, the page
shows a block with a restart button. Before you leave for a live run,
`./preflight.sh --event` checks Claude, `gh`, the VM and the caches.

Everything after `./framer ssh` runs in the VM shell it opens.

## Limits

- One SUT and one run: a demo, not a benchmark.
- Launch to done took 1 h 30 min.
- The session reported a cost of 55.37 USD.
- 35 of 45 beads merged.
- A merged property test failed at random mid-run.
- A ninth bug didn't merge before the stop.
- 7 of 10 worker questions had a scripted answer.
- Two merged test runners have known weak spots.
- The first try stopped before the build.
- The quick start hasn't been run from a fresh clone.

Writing stopped at T+75, and wrap ended at T+84. No money limit was set.
The other 10 beads were deferred when writing stopped.

The flaky property wasn't derandomized. Its failing case exposed the `irr`
bug. A fix bead derandomized it and pinned the case. The mutation job had
already left that test out, so the after mutation score likely reads low.

The ninth bug is a 30/360 accrual case, and no test on main confirms it. The
7 questions asked whether to set aside checks with no fair assert, such as
ones only a crash catches. One runner has a test that depends on file order.
The other counts "no tests collected" as a pass.

The first try stopped because the rig had no doctest support, so recon
counted 0 tests. The user chose a rig fix and a fresh run. The wrap's docs
budget ran out before its last prose. The report was rendered again from the
run's data afterward.

## The rig's own tests

`devbox run test` runs the bats suite in parallel, one job per core up to 16.
Set `FRAMER_TEST_JOBS` to change the count. `devbox run test-serial` runs one
test at a time, for a failure that shows only in parallel. `devbox run lint`
runs shellcheck on every script.

## License

MIT
