# Profile schema

A profile is one markdown file of tested tool knowledge for a language or a
cross-language concern. Recon reads it to offer candidates for each test
layer. The research skill writes new ones in the same shape at run time.
Every profile has the same front matter and the same seven sections in the
same order, so a reader never needs a special case.

## Rules

**The SUT's existing tools win.** When the SUT already uses a tool for a
job, recon reports that tool and runs it with the SUT's own config and
version pins. Profile candidates fill only the jobs the SUT has nothing for.
A profile command never overrides a SUT setting.

**Candidates, not choices.** A profile lists what fits and what it costs. It
never names a default, a coverage method, a CUT LINE or a layer count. Frank
picks at run time from recon evidence.

**Every command has a recorded result.** Each command record says what the
command printed and when it was checked. A command nobody ran says `[claude] unverified` in
place of a date.

**Every section is present.** A section with nothing in it says `None.` and
gives the reason in one sentence.

## Files

| Kind | Profile | Where its commands ran |
|---|---|---|
| Preset language | `profiles/<language>.md` | `profiles/samples/<language>/` |
| Preset cross-language | `profiles/<concern>.md` | `profiles/samples/<concern>/` |
| Researched | written by the research skill | the SUT, or a scratch project |

The skills contract (`docs/design/skills.md`) fixes the path for researched
profiles in the working repo.

A sample has the working repo's layout. Its `devbox.json` sits at the sample
root and its code sits in `sut/` beside it. Devbox stays out of the SUT tree
(lesson F13 in `docs/decisions/sandbox.md`).

## Front matter

```yaml
---
profile: python                    # file name without .md
kind: language                     # language or cross-language
origin: preset                     # preset or researched
checked: 2026-11-26                # oldest date in any command record
devbox: [python@3.13, uv@latest]   # packages the sample ran with
---
```

`checked` holds the oldest date, so one field shows how stale the file is.
Pre-warm reads `devbox` to fill the Nix store before the day.

## Sections

The seven H2 headings, in this order and with these names:

1. `## Detection`
2. `## Environment`
3. `## Candidates`
4. `## Tools`
5. `## Pitfalls`
6. `## Pre-warm`
7. `## Sources`

A short paragraph under the H1 gives the profile's scope, names what it
leaves to other profiles, and says where its commands ran.

### Detection

A table with the columns Signal and Means. A signal is a path or glob
relative to the SUT root, or a pattern inside a named file. Means takes one
of three forms.

| Means starts with | Says | Recon does |
|---|---|---|
| `existing: <tool> (<jobs>)` | the SUT already uses this tool for these jobs | drops those jobs' profile candidates |
| `commands:` | the SUT's own test commands live here | reads them and runs them first |
| anything else | project facts, such as the build tool | picks the Environment entry |

| Signal | Means |
|---|---|
| `uv.lock` | uv project. See Environment, uv. |
| `[tool.pytest.ini_options]` in `pyproject.toml` | existing: pytest (Unit, Component) |
| `tox.ini` | commands: tox environments run the SUT's tests |

A profile matches a SUT when any signal is present. More than one profile
can match the same SUT.

### Environment

How to install the SUT and its test dependencies under devbox. It starts
with a table of devbox packages (Package, Add when, Version checked). Then
comes one H3 per build tool. Each holds command records for installing the
SUT, adding a dev tool, and running a tool through the build tool.

### Candidates

One table with the columns Job, Candidate, Fits when and Cost. It has one
row per candidate. Jobs appear in this order, each at least once:

`E2E`, `API`, `Component`, `Unit`, `Coverage`, `Property`, `Mutation`, `Chaos`

A candidate is a tool with an entry under Tools, or a pointer to another
profile such as `browser.md`. A job with no candidate gets one row whose
Candidate cell is `None.` and whose Fits when cell gives the reason. Cost is
what the sample measured, such as install time, run time and files written.
Row order carries no preference.

### Tools

One H3 per tool named in Candidates. Each starts with four fields. A short
paragraph or config block may follow them. Command records come last.

```markdown
### pytest

- jobs: Unit, Component, API, E2E
- package: `pytest`
- version: 9.2.0
- docs: https://docs.pytest.org/en/stable/
```

`package` is the name to pass to a build tool's add command from
Environment. `version` is the one the sample ran.

A language profile's Coverage tool also names its Explore connector. A
paragraph under that tool's H3 names the script in
`.claude/skills/framer-run/tree/` that turns the tool's report into
Explore's tree, and a command record shows it run on a real report and
passed through `check.py`. A report format with no connector gets one from
the research skill, as its step 5b says.

### Pitfalls

One short paragraph per pitfall. Start with the symptom in bold. Then give
the cause and the fix. End with `Checked <date>.` or `[claude] unverified.`

### Pre-warm

What to fetch before the day so the run doesn't download it. That covers
devbox packages, package caches and container images. Use command records,
and include one install from the cache alone, offline or with the network
off.

### Sources

Every doc the profile relied on, one per line as
`- <title>: <URL> (read <date>)`. Use `(link checked <date>)` for a link
that was opened but not read. Each `docs` link under Tools appears here. A researched profile cites a source for every tool.

## Command records

A command record is a bullet holding the command in backticks, with three
sub-bullets.

```markdown
- `uv run pytest -q tests/unit`
  - does: runs one layer by directory
  - result: exit 0, `12 passed in 0.44s`
  - checked: 2026-11-26, sample, pytest 9.2.0
```

`does` says what the command is for. `result` gives the exit code, then the
output line that shows success or failure, then the time when it matters.
`checked` gives the date, where it ran (`sample` or `SUT`), and the tool
versions. A command nobody ran has `checked: [claude] unverified`.

A failing result is still a result. Record it with the pitfall that
explains it.

## How commands are written

Commands are written as typed at the SUT root inside the devbox environment.
From the working repo root, run one like this:

```sh
devbox run -- 'cd sut && uv run pytest -q tests/unit'
```

The sample has the same layout, so the same line works from
`profiles/samples/<name>/`. Pass the whole command as one single-quoted
argument. Devbox 0.17.2 showed three behaviors on 2026-11-26 that make this
form necessary.

`devbox run` starts in the directory holding `devbox.json`, not the current
one. Without `cd sut` the command runs at the working repo root.

Given more than one argument, devbox joins them and expands `$VAR` before
the command starts. A variable set inside the command comes out empty. A
single argument runs as written.

The command runs under `set -e`. In `a; b`, a failing `a` stops `b`.

Devbox turns newlines in the command into spaces. Keep each command on one
line. A multi-line `python -c` failed with `IndentationError` on 2026-11-26.
Put longer code in a file and run the file.

Devbox also squeezes runs of spaces inside a quoted command.
`devbox run -- 'echo "[a    b]"'` printed `[a b]` on 2026-11-26, so a grep
pattern with literal space runs matches nothing. Write ` *` instead.

Devbox's own commands, such as `devbox add`, run at the working repo root
with no wrapper. Their records say so in `does`.

Placeholders use angle brackets, like `<package>`. A result line shows what
the sample printed with the sample's own values. Keep single quotes out of
commands, since the wrapper uses them, and use double quotes inside.

## Reading a profile

Recon follows these steps for every profile, preset or researched.

1. Match. Check each profile's Detection signals against the SUT tree.
2. Existing first. Report each matching `existing:` row and drop the
   profile candidates for its jobs. Read each matching `commands:` row and
   prefer those commands to the profile's.
3. Offer. For each open job, take its Candidates rows. Fits when and Cost
   are evidence for Frank's pick.
4. Run. Take commands from Environment and Tools, fill the placeholders,
   and run them with the wrapper above.
5. Gap. If no language profile matches, call the research skill.

## Writing a profile

The research skill and people writing preset profiles follow the same steps.

1. Copy the skeleton below and keep every heading.
2. Set `origin: researched` for a profile written at run time.
3. Read current docs. Cite each one in Sources with the date read.
4. Run each command against the SUT or a scratch project. Only reversible
   work touches the SUT before Frank's picks.
5. Record each result as printed. Mark anything not run `[claude] unverified`.
6. Write `None.` and a reason for any empty section or job.
7. Set `checked` to the oldest command date.

## Skeleton

```markdown
---
profile: <name>
kind: language
origin: researched
checked: <YYYY-MM-DD>
devbox: [<package@version>]
---
# <Name> profile

<Scope, what this leaves to other profiles, and where its commands ran.>

## Detection

| Signal | Means |
|---|---|

## Environment

| Package | Add when | Version checked |
|---|---|---|

### <build tool>

- `<command>`
  - does:
  - result:
  - checked:

## Candidates

| Job | Candidate | Fits when | Cost |
|---|---|---|---|
| E2E | | | |
| API | | | |
| Component | | | |
| Unit | | | |
| Coverage | | | |
| Property | | | |
| Mutation | | | |
| Chaos | | | |

## Tools

### <tool>

- jobs:
- package:
- version:
- docs:

## Pitfalls

## Pre-warm

## Sources
```

## Checklist

A profile is valid when each of these holds. A lint can check them as text.

- Front matter has the five keys.
- The seven H2 headings appear in order.
- Candidates names all eight jobs.
- Each Candidate cell is a Tools H3, another profile's file name, or `None.`
- Each command record has `does`, `result` and `checked`.
- `checked` equals the oldest command date.
- A language profile's Coverage tool names its Explore connector.
