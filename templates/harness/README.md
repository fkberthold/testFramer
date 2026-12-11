# Test harness

`harness/run` runs every test layer present and exits 0 only when all pass.
`harness/run api` runs one layer. It works from any directory.

```
harness/run              # every layer present, cheapest first
harness/run unit api     # only these, in this order
harness/run -v e2e       # stream output while it runs
harness/run --list       # layers present
```

Exit 0 means everything passed, 1 means a layer failed, and 2 means bad arguments.

## Layers

A layer is present when `harness/<layer>/run` exists. The four layer names are
`unit`, `component`, `api` and `e2e`, run in that order. Each layer's tool was
picked for this system. The comment at the top of `harness/<layer>/run` says
which tool, where tests go and how they're named.

Black-box layers keep their tests in `harness/<layer>/`. Tests that must build
with the system under test live in `sut/` at its own test paths, and their
layer's `run` points the tool there. `SUT_TEST_PATHS` in `.framer/run.env`
names those paths, and the gate sends back a change anywhere else in `sut/`.

## Add a test

Add one file where the comment atop the layer's `run` says, named by its pattern.
The tool finds tests by path, so there's no list to edit.

1. Run `harness/run --list`, pick a layer and read the comment atop `harness/<layer>/run`.
2. Find the expectation the test checks in `.framer/expectations.md`, if it exists.
3. Write the test file in the system's own style, at a path its Map gives (see Their home). Give each test the provenance block below, and at least one assertion.
4. Take setup and teardown only from capabilities (see below). Never start the system in a test file.
5. Follow the parallel rules below.
6. Run `harness/run <layer>` and read the result line.
7. Break the line under test in this tree's `sut/`, rerun, see `FAIL`, then change it back. Against a shared SUT, change the expected value instead.

Each test says why it exists in four lines, in its docstring, or in a
comment block right above it in a language with no docstrings:

```
Driver: stake 1, doc-3
Proves: five coffees on a 1000 cent balance get 402, stock unchanged
Oracle: doc-3
Kind: spec
```

`Driver` names what called for the test: `stake <n>` (the nth line of
`.framer/stakes.md`), an expectation id such as `doc-3`, `inv-2` or
`dict-1`, `hole <path>:<lines>`, `survivor <mutant id>` or
`hotspot <path>`. `Proves` is the behavior. `Oracle` is the expectation
ids behind the expected value. `Kind` is `spec` when a doc, a person or an
invariant backs it, else `characterization`. `.framer/` files may be gone
by the time you read this, and the four lines still say why the test is
here. `harness/TRACE.md` lists every test's block with what scripts
measured for it: lines and branches covered, reruns passed and sampled
mutants killed.

A test backed only by current behavior, not by a doc or a person, says
`characterization` in its name, tag or docstring. When the system disagrees
with a documented expectation, keep the documented value and mark the test
with the tool's strict expected-failure marker, with the entry id and "real
bug" in the reason. A strict marker fails once the bug is fixed.

## Their home

Every test here is written to move into the system's own repo, so each
one follows that repo's conventions from the start. `.framer/conventions.md`
in the main checkout says how the system's own tests are written: the
framework, names, shared helpers, assertion style, markers, lint and
format commands, and its test command. Its Map sends each harness
directory to one of the system's own, so with `harness/unit/ -> tests/`,
`harness/unit/test_orders.py` moves to `tests/test_orders.py` in that repo.

- Write each test like the system's own, as Naming, Helpers and Assertions say.
- Put it under `harness/<layer>/` at the path it should have there.
- Shared helpers go in `harness/support/<name>/`, written like the system's.
- Never pick a path whose home is one of the system's own files.
- `run`, `env.sh`, `ready.sh` and `.gitignore` stay in the harness.

This prints a file's home, from the tree root:

```
python3 .claude/skills/framer-recon/conventions.py where "$(pwd)" harness/unit/test_orders.py
```

A test file runs unchanged in both places. Python imports the system by
module name, so a moved file needs no edit. JS and TS reach the system
through `FRAMER_SUT`, or by a path relative to the harness file, and the
move rewrites both into imports relative to the new place.

A test that uses the system's shared fixtures, such as pytest fixtures in
`tests/conftest.py`, gets them in the harness from its layer's `run`. For
pytest, `-p tests.conftest` with `$FRAMER_SUT` on `PYTHONPATH` loads that
file as a plugin. Add `-c "$FRAMER_SUT/pyproject.toml" --rootdir "$HARNESS_TREE"`
when the system's markers or options must apply. On a scratch project with
pytest 9.0.2, that ran a harness test on a `conftest.py` fixture under
`--strict-markers`. A file only the harness needs, such as a bridge
`conftest.py`, goes on conventions.md's `Skip:` line.

The gate's conv-check lays each bead's files at their homes in a copy of
`sut/`, then runs the system's lint, format check and test command on them
there. A failure goes back to the worker with the output.

## Parallel rules

Copies of this harness can run at once, one per git worktree. These rules
keep them from colliding.

- Never write a host, port or URL into a test.
- Read them from variables a capability exports.
- Start every created record's name with `$HARNESS_RUN_ID`.
- Assert only on records the test created.
- Never assert on the size of a shared collection.
- Write temp files under `$HARNESS_RESULTS`, never a fixed path.
- Clean up only records with your own prefix.

When each worktree runs its own copy of the system, the capability that starts
it sets `COMPOSE_PROJECT_NAME=framer-$FRAMER_BEAD` and binds no fixed host
ports. It lets the OS pick them, reads them back and exports them.

A process the harness starts never takes a fixed port, on main too. Recon's
stand-up can still hold the system's usual port when the harness runs on
main at wrap, and one run failed that way. The capability's `env.sh` keeps
its port variable when it's set, else takes one from
`harness/run --free-port`, and exports it. `harness/run` sources `env.sh`
once, so the layers and any script that sources it again get the same
port. `FRAMER_PORT_OFFSET` only maps a port for the user's browser, so never
use it to dodge a collision.

```
# harness/support/lifecycle/env.sh: a port for the SUT this harness starts
_here=$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)
: "${SUT_PORT:=$("$_here/../../run" --free-port)}"
export SUT_PORT SUT_URL="http://127.0.0.1:$SUT_PORT"
unset _here
```

## The tree's SUT

A test in a worktree runs that worktree's `sut/`, and a bead's break goes
there. Deps come from one install at the main checkout, which
`FRAMER_ROOT` names. `FRAMER_SUT` names this tree's `sut/`.

For a Python SUT the runner puts the tree's import root first on
`PYTHONPATH`: `sut/src` in a src layout, else `sut`. It does this after
every `env.sh`, so it beats the shared venv's editable install and any
path an `env.sh` set. A console script in that venv imports the tree's
code too, since a child inherits `PYTHONPATH`. The runner also deletes
`__pycache__/` under `sut/` and sets `PYTHONDONTWRITEBYTECODE=1`, so a
fast same-size break never runs a stale cache.

- Take the venv from `$FRAMER_ROOT/.venv`, never a worktree's.
- Never point a variable at `$FRAMER_ROOT/sut`.
- Pass `os.environ` on to a subprocess the test starts.
- Another layout: prepend `$FRAMER_SUT/<dir>` to `PYTHONPATH` in `env.sh`.

A test finds a SUT file, such as a template or a data file, through
`$FRAMER_SUT`, never a path relative to the test file. Wrap's mutation run
copies the harness beside a SUT copy that has no `sut/`, and sets
`FRAMER_SUT` there. In run 7 a test read `parents[2]/sut/...`, failed the
mutation run's clean pass and was dropped from the after score.

A layer that needs a test package the SUT doesn't install, such as a
property tool, pins it in `harness/<layer>/requirements.txt`, and its `run`
script installs from that file. The per-merge mutation run installs the
same file into its copy. In run 9 the unit runner named hypothesis only in
its `run` script, and the mutation run couldn't import it from then on.

A JS layer pins such a package in `harness/package.json`, or in
`harness/<layer>/package.json`, beside the lock npm writes. This writes
both and installs nothing:

```
npm install --prefix harness --save-dev --package-lock-only fast-check@<version>
```

`harness/run` installs each into `harness/results/deps` and starts every
layer with `NODE_OPTIONS` set to load a resolve hook. A bare import that
fails, such as `fast-check`, then tries those packages, this tree's `sut/`
and main's. So a layer's `run` installs nothing and adds no hook of its
own, and calls plain `node`. The mutation run installs the same files
into its copy and loads the same hook. In smoke run cc-smoke-1 the e2e
runner installed fast-check for itself, the copy ran plain node, and the
run had no after score.

In run 7 an `env.sh` sent a worktree's tests to main's `sut/`, so a break
in the worktree stayed green and no mutant could be traced to a test.
Another language needs the same rule by its own means. The language
profile says how.

## Results

Each run rewrites `harness/results/summary.json`. The directory is ignored by
git, and so is `__pycache__/` anywhere under `harness/`.

```
{"bead": "main", "run_id": "main-1764160020-4242", "result": "fail", "seconds": 14,
 "layers": [
  {"layer": "api", "result": "fail", "exit": 1, "seconds": 9,
   "tests": 4, "failures": 1, "errors": 0, "skipped": 0,
   "log": "harness/results/api.log", "junit": "harness/results/api.xml"}]}
```

`result` is `pass`, `fail` or `timeout`. The counts come from the layer's JUnit
XML and are `null` when it writes none. A layer fails if it exits non-zero or
its JUnit file lists a failure or error. A failed layer's last 40 lines of log
print under its `FAIL` line.

## Capabilities

Shared setup lives in `harness/support/<name>/`, one directory per capability.
Tests use what it provides and never write their own setup or teardown.

A capability can export settings to every layer through
`harness/support/<name>/env.sh`. The runner sources each one, in name order,
before any layer runs. An `env.sh` exports variables, finishes in a second or
two and is safe to source twice. It uses `return`, never `exit`. If it returns
non-zero, no layer runs and its error output is shown.

```
# harness/support/lifecycle/env.sh
export SUT_URL="http://localhost:8000"
```

Before any `env.sh`, the runner sources `.framer/test.env` from the tree
root if it exists. Recon's stand-up wrote it with the settings the system
needed when recon ran its tests, such as a database host and password. It
sets `FRAMER_TREE` to the tree root and `FRAMER_ROOT` to the main checkout
first. A path to a tracked file starts at `FRAMER_TREE`, and a path to the
venv or another untracked install starts at `FRAMER_ROOT`.
An `env.sh` can rely on those values instead of copying them.

The runner also leaves out two lists of the system's own tests, from the
main checkout's `.framer/`. `slow.txt` holds tests over recon's slow-test
cap, which recon runs once in the background. `deselect.txt` holds tests
the user chose to drop. pytest gets both as `--deselect` flags through
`PYTEST_ADDOPTS`. A layer on another runner reads the files that
`FRAMER_SLOW` and `FRAMER_DESELECT` name and skips those ids its own way.

A capability that needs a service ships `harness/support/<name>/ready.sh`.
It exits 0 once the service accepts connections, such as through the
service's own check run in its container, or a health URL. After the `env.sh` files, the runner runs each
`ready.sh` once a second until it passes. Past `HARNESS_READY_TIMEOUT`
seconds (default 60) no layer runs, and its output is shown. A service
started a moment ago, such as a database container, isn't ready yet.

```
# harness/support/lifecycle/ready.sh
docker compose -p framer-recon exec -T postgres pg_isready -q
```

## Add a layer

Create `harness/<layer>/run`. The runner starts it in its own directory with
the variables below set. Its opening comment answers six questions, so an
agent can add a test after reading only that file and this one.

```
#!/usr/bin/env bash
# <layer> layer
# Tool: <name and version>
# Tests go in: <directory>
# File names: <pattern>
# Run one file: <command from the tree root, setting any HARNESS_ variable the tests read>
# Setup comes from: <capability fixtures or variables>
# Expected failure marker: <this tool's strict marker, or none>
set -euo pipefail
exec devbox run -c "$HARNESS_TREE" -- <tool> <args> <junit flag> "$HARNESS_JUNIT" "$HARNESS_DIR/$HARNESS_LAYER"
```

`run` exits 0 only when every test passes, including when it finds no tests.
It writes JUnit XML to `$HARNESS_JUNIT` if the tool can. Tools come from the
root `devbox.json`, so run them with `devbox run -c "$HARNESS_TREE" --`. That
starts the tool in the tree root, so pass the layer as
`"$HARNESS_DIR/$HARNESS_LAYER"`, never `.`, or the tool also collects
`sut/`. Add tool caches and virtualenvs to `harness/<layer>/.gitignore`.

## Variables

| Variable | Set by | Value |
|---|---|---|
| `FRAMER_BEAD` | caller, default `main` | the bead being worked, names data and stacks |
| `HARNESS_RUN_ID` | runner | `<bead>-<epoch>-<pid>`, unique per run |
| `HARNESS_DIR` | runner | this directory, absolute |
| `HARNESS_TREE` | runner | the checkout holding it, main or a worktree |
| `HARNESS_RESULTS` | runner | `harness/results`, absolute |
| `HARNESS_LAYER` | runner | the layer running |
| `HARNESS_JUNIT` | runner | where the layer writes JUnit XML |
| `HARNESS_TIMEOUT` | caller, default 900 | seconds before a layer is stopped |
| `HARNESS_TAIL` | caller, default 40 | log lines shown for a failed layer |
| `HARNESS_READY_TIMEOUT` | caller, default 60 | seconds to wait for each `ready.sh` |
| `FRAMER_TREE` | runner | same as `HARNESS_TREE`, for `.framer/test.env` |
| `FRAMER_ROOT` | runner | the main checkout, which holds the shared venv and `.framer/` lists |
| `FRAMER_SUT` | runner | this tree's `sut/`, absolute |
| `PYTHONPATH` | runner, Python SUT only | this tree's import root first, then the caller's |
| `NODE_OPTIONS`, `NODE_PATH`, `FRAMER_JS_DEPS` | runner, JS harness or SUT only | the hook, and the folders a bare import falls back to |
| `FRAMER_SLOW`, `FRAMER_DESELECT` | runner | the slow and deselect lists, when they exist |
