# Decision: model and effort per task

**Status: accepted [frank], 2026-11-27.** Bead testFramer-own.71. Measurements
in `rehearsals/models-1.md`.

Set `model` and `effort` on every agent, and run the reading lanes, docs and
the planner on Opus 5.5 at low effort and the lanes that run commands on
Sonnet 5.5 at medium. Measured on kiosk, recon then ends at 120 to 126 s
instead of 188 s, with every graded line right in 2 of 2 runs once the
coverage agent gets a two-line fix. Leave the session on Opus 5.5 at medium,
and pin that effort in the rig's settings. Fable 5.2 and Haiku 5.5 win no
task on time at acceptable quality.

## Table

Times are seconds on kiosk. "Now" is today's rig (every lane inherits an
Opus medium session) from 6 runs. "Proposed" is the recommended setting. n
is the run count behind the proposed figure.

| Task | Model | Effort | Now | Proposed (n) | Quality at the proposed setting | Confidence |
|---|---|---|---|---|---|---|
| recon map | opus | low | 46 | 24 (4) | right in 4 of 4 | medium |
| recon surface | opus | low | 49 | 27 (4) | 9 routes in 4 of 4. Sonnet miscounted in 4 of 7 | medium |
| recon stakes | opus | low | 41 | 23 (4) | money path and suspect line in 4 of 4 | medium |
| recon tools | opus | low | 82 | 33 (4) | done in 4 of 4, picks matched the shape | medium |
| recon standup | sonnet | medium | 110 | 47 (7) | up with `--factory` in 7 of 7 | high |
| recon tests | sonnet | medium | 103 | 48 (7) | ran the suite, 18 pass, in 7 of 7 | medium |
| recon coverage | sonnet | medium | 134 | 63 (2) | 70% line in 2 of 2 with the fix below, 2 of 7 without | low |
| framer-docs | opus | low | 93 | 43 (7) | both planted items in 13 of 13 on the three fixtures, about 22 entries against 29 to 40 | medium |
| report writer | session | session | 14 to 30 after the last lane | same | final, fits, conflict picked in 20 of 20 | medium |
| framer-plan | opus | low | 124 to 154 | 73 to 74 (2) | check-plan ok, bug and conflict carried, 2 of 2 | medium |
| framer-worker | opus | low | 84 | 48 to 65 (2) | test catches the planted bug in 2 of 2 | low |
| gate show | session | session | 30 | same | 73 of 73 diff lines in 7 of 7, every model | high |
| session | opus | medium, pinned | | | | medium |

Recon end to end, kiosk: 188 s now (smoke 6: 168 to 205), 120 to 126 s
proposed. Library and CLI: 106 and 110 s against 149 to 170 s in smoke 7.
The draft plan is done at 203 to 220 s against 254 to 292 s.

The coverage fix replaces "Record line and branch coverage" in
`agents/framer-recon-coverage.md` step 5 with:

```
   Record line and branch coverage as two numbers. The LINE figure is line
   coverage only. A branch flag like `--cov-branch` folds branches into the
   total, so read the line count from the per-file Stmts and Miss columns.
```

Without it, Sonnet and Opus low lanes added `--cov-branch` and reported
64% as line coverage in 5 of 9 kiosk runs, and ran no trial in 1 more.

## Why this split

The end of recon is set by the slowest of standup, tests and coverage, plus
about 30 s of shape work before the lanes start and 14 to 30 s of report
after. Those three lanes run real commands and wait on each other. Sonnet
medium halves them and stayed right on stand-up and tests in every run.

Map, surface, stakes and tools finish long before that under any model, so
their speed buys nothing past a point. Opus low is about as fast as Sonnet
there (23 to 33 s against 20 to 52 s) and didn't miscount. Docs is the oracle
source. Opus low found both planted items in all 13 runs on the three
fixtures and kept docs off the critical path. Opus medium writes about half
again as many entries, but at 93 s it becomes the last lane. If Frank wants
the wider oracle list, docs on Opus medium costs about 30 s of recon.

The planner at Opus low took half the time of Opus medium with the same
check-plan result. The worker, plan and gate didn't separate the models on
quality in these trials, so time decided. Only one worker bead shape was
tried, a single API test. A capability bead may need more.

## Fable 5.2 and Haiku 5.5

Fable at low effort was slower than Opus at medium on every lane but docs,
and its lane costs were 8 times Sonnet's (4.20 USD against about 0.50 per
recon). Its docs lane wrote 44 entries, the most of any run, in 107 s. Its
plan took 143 s and its worker 78 s. Nothing in the table needs it.

Haiku was fastest at the gate (17 to 20 s) and fine as a worker (91 s, test
caught the bug). Its tests lane skipped running the suite in 1 of 1 runs, so
it holds no lane.

## How the settings interact

The session model reaches an agent only when the agent sets no `model`.
Precedence, first match wins: the Agent call's `model`, the agent's `model`
field, `CLAUDE_CODE_SUBAGENT_MODEL`, the session's model. Effort follows the
same order, with one twist. An agent with no `effort` takes the session's
effort only when it runs the same model. On any other model it takes that
model's default, which is medium for all four. `CLAUDE_CODE_EFFORT_LEVEL`
overrides everything, frontmatter included (docs, not run here).

Skill frontmatter does much less than agent frontmatter here. framer-run
starts framer-recon, framer-plan and framer-gate through the Skill tool. A
skill run that way keeps the session's model, so `model:` on those skills
does nothing. Its `effort:` lasts for the rest of the turn, which in an
EARLY run is the whole run. A skill started by slash command, like
framer-start-early, runs the entire turn on its `model:`. The clean way to
give framer-plan its own setting is `context: fork` with `model: opus` and
`effort: low`. A forked probe ran as its own subagent and left the session's
effort alone. framer-plan now runs forked. It reads its inputs from files,
and one EARLY trial passed check-plan (see Changes made).

The session's effort today isn't what the smoke runs measured. Frank's user
settings say `effortLevel: xhigh`. Headless `-p` runs ignored it, so every
smoke run and every run here ran medium. This interactive session's
transcript shows xhigh. I suspect a real `--go` launch runs the session at
xhigh, and every lane with no `effort` inherits xhigh, which is slower than
anything measured. Setting `effort` on every agent fixes the lanes. Adding
`"effortLevel": "medium"` to `templates/claude/settings.json` pins the
session, since project settings beat user settings.

Accepted values, checked on Claude Code 2.1.332:

| Where | Model | Effort |
|---|---|---|
| agent frontmatter | `haiku`, `sonnet`, `opus`, `fable`, a full ID, `inherit` | `low`, `medium`, `high`, `xhigh`, `max`. A bad value is dropped without error |
| Agent tool call | alias only | same five |
| skill frontmatter | as `/model`, or `inherit` | same five |
| `claude -p` | `--model <alias or ID>` | `--effort <level>`, `--settings '{"effortLevel":...}'`, `CLAUDE_CODE_EFFORT_LEVEL` |
| session settings | `model` | `effortLevel`, `low` to `xhigh` (no `max`) |

Aliases resolved to `claude-haiku-5-5`, `claude-sonnet-5-5`,
`claude-opus-5-5` and `claude-fable-5-2`. Use aliases in frontmatter so the
rig follows new releases.

## If a model is unavailable

Add `--fallback-model sonnet` to the launch line in `setup_framer.sh`. With a
bad `--model`, a run answered on Sonnet. The docs say the chain fires on
overload, outage and server errors, not on rate limits, and that subagents
use it too. The subagent part isn't verified.

If Opus is out for the day, such as a hit Opus limit, start the session with
`--model sonnet` and set `CLAUDE_CODE_SUBAGENT_MODEL=sonnet` with
`CLAUDE_CODE_SUBAGENT_MODEL_FORCE=1`. The force flag moved an agent with its
own `model:` onto Sonnet in a probe. Expect the Sonnet misses above: route
counts on surface and about 17 docs entries instead of 22. If Sonnet is out,
the same two variables with `opus` put every lane on Opus, and recon goes
back to about 150 s at low effort.

## Changes made

Frank accepted the table and the coverage fix. All five rig changes are in.

1. `model` and `effort` on the 8 lane agents and framer-worker.
2. The coverage agent's step 5 text above.
3. `"model": "opus"` and `"effortLevel": "medium"` in `templates/claude/settings.json`.
4. `--fallback-model sonnet` on the launch line in `setup_framer.sh`. The VM runs the same script, so it gets the same line.
5. framer-plan has `context: fork`, `model: opus` and `effort: low`.

The fork went in after one EARLY trial on kiosk. The forked planner ran as an
Opus low subagent and passed check-plan. Its plan step took 86 s from the
Skill call to the end of the run, against 87 s unforked on the same rig.
That's one run each, so I read it as equal speed. The fork's gain is that the
planner keeps low effort whatever the session runs at.

Still open: rehearse once interactive to confirm the session's effort.
