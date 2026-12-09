---
profile: python
kind: language
origin: preset
checked: 2026-11-26
devbox: [python@3.13, uv@latest, poetry@latest]
---
# Python profile

Covers Python test tools and the uv, pip and poetry build tools under devbox.
Browser E2E, schema-driven API tests, databases and network chaos live in the
cross-language profiles.

Every record below ran on 2026-11-26 in `profiles/samples/python/` on a NixOS
host with devbox 0.17.2. `check.sh` beside the sample re-runs all of them.

## Detection

| Signal | Means |
|---|---|
| `pyproject.toml`, `setup.py`, `setup.cfg`, `requirements*.txt` | Python project |
| `uv.lock` | uv project. See Environment, uv. |
| `poetry.lock`, or `[tool.poetry]` in `pyproject.toml` | poetry project. See Environment, poetry. |
| `requirements*.txt` and no lock file | pip project. See Environment, pip. |
| `Pipfile`, `pdm.lock`, `hatch.toml` | pipenv, PDM or Hatch. No preset, so research it. |
| `requires-python` in `pyproject.toml`, `.python-version` | Python version to add to devbox |
| `[tool.pytest.ini_options]`, `pytest.ini`, `conftest.py` | existing: pytest (Unit, Component) |
| `unittest.TestCase` in tests and no pytest config | existing: unittest (Unit, Component). pytest can run these too. |
| `tox.ini`, `noxfile.py` | commands: tox environments or nox sessions run the SUT's tests |
| `.coveragerc`, `[tool.coverage.*]`, `pytest-cov` in dependencies | existing: coverage.py (Coverage) |
| `hypothesis` in dependencies, `@given` in tests | existing: Hypothesis (Property) |
| `[tool.mutmut]`, `[mutmut]` in `setup.cfg`, `cosmic-ray` in dependencies | existing: mutmut or cosmic-ray (Mutation) |
| `pytest` in `.github/workflows/*.yml` | commands: the CI job runs the SUT's tests |

## Environment

Add the Python that matches the SUT's `requires-python` or `.python-version`.
Add the three env entries below to the working repo's `devbox.json` in the
same commit.

| Package | Add when | Version checked |
|---|---|---|
| `python@<major.minor>` | always, matching the SUT | 3.13.15 from `python@3.13`. `python@latest` gave 3.14.4. |
| `uv@latest` | always | 0.12.22 |
| `poetry@latest` | poetry project, after the env entries | 2.4.3 |

```json
"env": {
  "DEVBOX_PYPROJECT_DIR": "$PWD/sut",
  "UV_PYTHON_DOWNLOADS": "never",
  "UV_PYTHON_PREFERENCE": "only-system"
}
```

`DEVBOX_PYPROJECT_DIR` points devbox's poetry plugin at the SUT (see
Pitfalls). The two uv entries keep uv on devbox's Python, so host and VM
behave alike. Devbox expands `$PWD` to the directory holding `devbox.json`,
even when called from `sut/`.

Devbox's Python plugin makes one venv at `<working dir>/.venv` and points
`VENV_DIR` and `UV_PROJECT_ENVIRONMENT` at it. uv and pip install there,
outside the SUT tree. Poetry uses `sut/.venv` instead. Recon installs the
SUT into main's venv, and every worktree shares it for deps. Its editable
install imports main's `sut/`, so `harness/run` puts the tree's import root
first on `PYTHONPATH` (see Pitfalls). Take the venv from
`$FRAMER_ROOT/.venv` in a layer or `env.sh`.

### devbox

- `devbox add python@<version>`
  - does: adds or replaces the Python package, run at the working repo root
  - result: exit 0, 490 ms with 3.14 already in the Nix store
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox run -- 'cd sut && pwd'`
  - does: shows the wrapper lands in the SUT
  - result: exit 0, `.../profiles/samples/python/sut`
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox run --pure -- 'cd sut && command -v pip || echo no pip on PATH'`
  - does: drops the host PATH, run at the working repo root
  - result: exit 0, `no pip on PATH`. Without `--pure` it found the host's pip.
  - checked: 2026-11-26, sample, devbox 0.17.2

### uv

- `uv sync --locked`
  - does: installs the SUT and its dev group from `uv.lock`. Fails on a stale lock.
  - result: exit 0, `Installed 29 packages in 17ms`, 4.7 s including venv creation
  - checked: 2026-11-26, sample, uv 0.12.22
- `uv add --dev <package> ...`
  - does: adds a test tool to `pyproject.toml` and `uv.lock`
  - result: exit 0, then `12 passed in 1.18s` from the new pytest
  - checked: 2026-11-26, sample copy with no dev group, uv 0.12.22
- `uv run --with <package> <command>`
  - does: adds a tool for one run and leaves `pyproject.toml` and `uv.lock` alone
  - result: exit 0, `12 passed in 0.59s`, both files' md5 unchanged
  - checked: 2026-11-26, sample copy with no dev group, uv 0.12.22

### pip

The venv comes from devbox, so activate it first. Call pip as `python -m pip`.

- `. "$VENV_DIR/bin/activate" && python -m pip install -e . -r requirements-dev.txt`
  - does: installs the SUT editable plus its test requirements
  - result: exit 0, `Successfully installed anyio-4.16.0 ...`, 12.6 s
  - checked: 2026-11-26, sample copy, pip 26.2.1
- `. "$VENV_DIR/bin/activate" && uv pip install -e . -r requirements-dev.txt`
  - does: the same install through uv
  - result: exit 0, `Installed 29 packages in 4ms`, 3.8 s including venv creation
  - checked: 2026-11-26, sample copy, uv 0.12.22
- `. "$VENV_DIR/bin/activate" && python -m pip install --group dev -e .`
  - does: installs a PEP 735 `[dependency-groups]` group with no requirements file
  - result: exit 0, `Successfully installed anyio-4.16.0 ...`, 12.8 s
  - checked: 2026-11-26, sample copy, pip 26.2.1
- `. "$VENV_DIR/bin/activate" && uv pip install <package>`
  - does: adds one test tool to the venv
  - result: exit 0, `pytest-timeout` installed, then `20 passed in 2.61s` with `--timeout=30`
  - checked: 2026-11-26, sample copy, uv 0.12.22
- `. "$VENV_DIR/bin/activate" && python -m pytest -q`
  - does: runs the suite from the activated venv
  - result: exit 0, `20 passed in 2.66s`
  - checked: 2026-11-26, sample copy, pytest 9.2.0

### poetry

Set `DEVBOX_PYPROJECT_DIR` before `devbox add poetry@latest`. Poetry 2.4.3
writes added tools to PEP 735 `[dependency-groups]`, the table uv uses.

- `devbox add poetry@latest && devbox run -- true`
  - does: adds poetry at the working repo root and proves devbox still runs
  - result: exit 0
  - checked: 2026-11-26, sample copy, poetry 2.4.3
- `timeout 300 poetry add --group dev <package> ...`
  - does: adds test tools to `pyproject.toml` and `poetry.lock`
  - result: exit 0, `Writing lock file`, 5.7 s
  - checked: 2026-11-26, sample copy, poetry 2.4.3
- `poetry install`
  - does: installs the SUT and its groups into `sut/.venv`
  - result: exit 0, `Installing the current project: tally (0.1.0)`, 2.7 s
  - checked: 2026-11-26, sample copy, poetry 2.4.3
- `poetry run pytest -q`
  - does: runs the suite in poetry's venv
  - result: exit 0, `20 passed in 2.87s`
  - checked: 2026-11-26, sample copy, poetry 2.4.3
- `poetry env info --path`
  - does: shows which venv poetry uses
  - result: exit 0, `.../sut/.venv`
  - checked: 2026-11-26, sample copy, poetry 2.4.3

## Candidates

| Job | Candidate | Fits when | Cost |
|---|---|---|---|
| E2E | pytest | CLI SUT. Run it with `subprocess` and check stdout and exit code. | 2 tests, 0.30 s. No new packages. |
| E2E | `browser.md` | the SUT has a web UI | see that profile |
| E2E | httpx | service with no UI. Drive the stood-up stack over HTTP. | as the API row |
| API | httpx | HTTP service, started in a fixture or already stood up | 2 tests, 1.0 s. One package. |
| API | framework test clients | FastAPI, Flask or Django. Requests run in process, no socket. | not measured |
| API | `api.md` | the SUT publishes an OpenAPI or GraphQL schema | see that profile |
| Component | pytest | a module with collaborators faked in process by `monkeypatch` or unittest.mock | 4 tests, 0.16 s. No new packages. |
| Unit | pytest | any Python SUT. It also runs `unittest.TestCase` classes. | 12 tests, 0.29 s |
| Coverage | pytest-cov | pytest is the runner | 3.5 s wall for 20 tests, against 2.7 s without it. Writes `.coverage`. |
| Coverage | coverage.py | the runner isn't pytest, or a total or JSON is wanted for recon | `report --format=total` prints one number |
| Coverage | coverage.py | E2E tests start the SUT as a Python subprocess. Needs `patch`. | `cli.py` reached 81% from E2E alone |
| Property | Hypothesis | pure functions with invariants. The top layer for a library. | 2 properties, 100 examples each, 0.17 s |
| Property | `api.md` | property tests driven by an HTTP schema | see that profile |
| Mutation | mutmut | unit and component tests over in-process code, on Linux or macOS. CLI tests run as a subprocess need `mutsub.sh`. | 135 mutants in 4.3 s. Writes `mutants/`. |
| Chaos | unittest.mock | a collaborator's failure, injected with `side_effect` | 1 test in the component suite |
| Chaos | `chaos.md` | network or process faults between services | see that profile |

## Tools

### pytest

- jobs: Unit, Component, API, E2E
- package: `pytest`
- version: 9.2.0
- docs: https://docs.pytest.org/en/stable/

pytest runs `unittest.TestCase` classes, but fixtures and parametrize don't
work inside them.

- `uv run pytest -q`
  - does: runs every test
  - result: exit 0, `20 passed in 2.37s`
  - checked: 2026-11-26, sample, pytest 9.2.0
- `uv run pytest -q tests/<layer>`
  - does: runs one layer by directory
  - result: exit 0. unit `12 passed in 0.29s`, component `4 passed in 0.16s`, api `2 passed in 1.00s`, e2e `2 passed in 0.30s`
  - checked: 2026-11-26, sample, pytest 9.2.0
- `uv run pytest -q --junitxml=results.xml`
  - does: writes machine-readable results
  - result: exit 0, `20 passed in 1.78s`, `results.xml` written
  - checked: 2026-11-26, sample, pytest 9.2.0

### httpx

- jobs: API, E2E
- package: `httpx`
- version: 0.28.1
- docs: https://www.python-httpx.org/

The sample's fixture starts the server on port 0 in a thread, so parallel
runs don't collide. Against a stood-up stack, point the base URL at it.

- `uv run pytest -q tests/api`
  - does: runs the HTTP tests
  - result: exit 0, `2 passed in 1.00s`
  - checked: 2026-11-26, sample, httpx 0.28.1

### unittest.mock

- jobs: Chaos
- package: none, standard library
- version: Python 3.13.15
- docs: https://docs.python.org/3/library/unittest.mock.html

`mock.patch("<module>.<name>", side_effect=<exception>)` makes a
collaborator fail on cue. pytest's `monkeypatch` fixture does the same job.

- `uv run pytest -q tests/component`
  - does: runs component tests, one with an injected fault
  - result: exit 0, `4 passed in 0.16s`
  - checked: 2026-11-26, sample, Python 3.13.15

### framework test clients

- jobs: API
- package: ships with the framework
- version: [claude] unverified
- docs: https://fastapi.tiangolo.com/tutorial/testing/, https://flask.palletsprojects.com/en/stable/testing/, https://docs.djangoproject.com/en/stable/topics/testing/tools/

FastAPI's `TestClient`, Flask's `app.test_client()` and Django's `Client`
send requests without a socket. The sample has no framework, so none of this
ran. A SUT that already uses one has it as an existing tool.

### pytest-cov

- jobs: Coverage
- package: `pytest-cov`
- version: 7.1.0
- docs: https://pytest-cov.readthedocs.io/en/latest/

Bare `--cov` reads `source` from the coverage config.

- `uv run pytest -q --cov --cov-report=term-missing`
  - does: runs the suite with line and branch coverage
  - result: exit 0, `TOTAL 61 2 8 1 96%`
  - checked: 2026-11-26, sample, pytest-cov 7.1.0, coverage 7.17.5
- `uv run pytest -q --cov --cov-report=term tests/e2e`
  - does: measures code that E2E tests reach through a subprocess
  - result: exit 0, `src/tally/cli.py 14 2 2 1 81% 11-12`. Without `patch` it printed `No data was collected`.
  - checked: 2026-11-26, sample, pytest-cov 7.1.0, coverage 7.17.5
- `uv run --with pytest-cov pytest -q --cov=<package>`
  - does: coverage for recon without editing the SUT
  - result: exit 0, `12 passed in 0.59s`, `pyproject.toml` and `uv.lock` unchanged
  - checked: 2026-11-26, sample copy with no dev group, pytest-cov 7.1.0
- `uv run --with pytest-cov pytest -q --cov=<package> --cov-config=<rig file>`
  - does: follows a CLI the tests run by name or with `sys.executable -m`, from a rig file holding `[run]` and `patch = subprocess`, with no SUT edit
  - result: exit 0, `pk/__main__.py 6 0 100%`. Without the file it read `6 6 0%`.
  - checked: 2026-12-03, sample, pytest-cov 7.1.0, coverage 7.18.0
- `COVERAGE_PROCESS_START=<rig file> coverage run --rcfile=<rig file> -m pytest -q && coverage combine --rcfile=<rig file>`
  - does: the same before coverage 7.10, with `parallel = true` in the rig file and a `.pth` holding `import coverage; coverage.process_startup()` in the venv
  - result: exit 0, `pk/__main__.py 6 0 100%`
  - checked: 2026-12-03, sample, coverage 7.9.2, pytest 9.2.0

### coverage.py

- jobs: Coverage
- package: `coverage`
- version: 7.17.5
- docs: https://coverage.readthedocs.io/en/latest/

The `patch` setting needs coverage 7.10 or later. With it, `report` combines
the per-process data files itself.

```toml
[tool.coverage.run]
source = ["<package>"]
branch = true
patch = ["subprocess"]
```

- `uv run coverage run -m pytest -q`
  - does: runs the suite under coverage
  - result: exit 0, `20 passed in 1.69s`
  - checked: 2026-11-26, sample, coverage 7.17.5
- `uv run coverage report`
  - does: prints the per-file table
  - result: exit 0, `TOTAL 61 2 8 1 96%`
  - checked: 2026-11-26, sample, coverage 7.17.5
- `uv run coverage report --format=total`
  - does: prints the total alone, for the recon report
  - result: exit 0, `96`
  - checked: 2026-11-26, sample, coverage 7.17.5
- `uv run coverage json -o coverage.json`
  - does: writes per-file and per-line data for finding holes
  - result: exit 0, `Wrote JSON report to coverage.json`
  - checked: 2026-11-26, sample, coverage 7.17.5

Explore's connector for this report is `../.claude/skills/framer-run/tree/coveragepy.py`. Its
`../.claude/skills/framer-run/tree/cobertura.py` reads the same run's `coverage xml` and gives the same
counts.

- `python3 ../.claude/skills/framer-run/tree/coveragepy.py coverage.json --base . --out coverage.tree.json && python3 ../.claude/skills/framer-run/tree/check.py coverage.tree.json`
  - does: turns the JSON report into an Explore coverage tree and validates it
  - result: exit 0, `coverage.tree.json: ok, coverage (coverage.py json): 1 groups, 6 files`
  - checked: 2026-12-04, fixture sut-ci, coverage 7.18.0

### Hypothesis

- jobs: Property
- package: `hypothesis`, plus `hypothesis[cli]` and `black` for the ghostwriter
- version: 6.170.17
- docs: https://hypothesis.readthedocs.io/en/latest/

Failing examples are saved in `.hypothesis/examples` under the directory
pytest runs in, and replay first on the next run.

- `uv run pytest -q <test file> --hypothesis-show-statistics`
  - does: shows how many examples each property ran
  - result: exit 0, `100 passing, 0 failing, and 0 invalid test cases`
  - checked: 2026-11-26, sample, Hypothesis 6.170.17
- `uv run pytest -q <test file> --hypothesis-seed=0`
  - does: makes a run repeatable
  - result: exit 0, `2 passed in 0.17s`
  - checked: 2026-11-26, sample, Hypothesis 6.170.17
- `uv run --with "hypothesis[cli]" --with black hypothesis write <module.function>`
  - does: drafts a property test from a signature, without editing the SUT
  - result: exit 0, prints `def test_fuzz_split(total_cents: int, people: int) -> None:`, 0.8 s
  - checked: 2026-11-26, sample, Hypothesis 6.170.17
- `uv run --with "hypothesis[cli]" --with black hypothesis write --style pytest --except ValueError <module.function>`
  - does: drafts a contract-first skeleton for a typed pure function, rejecting the documented error
  - result: exit 0 in 0.4 s warm. `hypothesis write tally.stats.shorten` printed `def test_fuzz_shorten(word: str, limit: int) -> None:` with `except ValueError: reject()` and no assert. The draft passed, `1 passed in 0.54s`, and `provenance.py list` counted 0 asserts. Without `--style pytest` and with no pytest in the env it printed a `unittest.TestCase` class.
  - checked: 2026-12-04, fixture sut-ci, Hypothesis 6.170.28

### mutmut

- jobs: Mutation
- package: `mutmut`
- version: 3.8.1
- docs: https://mutmut.readthedocs.io/en/latest/

Version 3.6 renamed `paths_to_mutate` to `source_paths` and deprecated
`tests_dir`. Older examples on the web use the old keys.

```toml
[tool.mutmut]
source_paths = ["src/<package>"]
pytest_add_cli_args_test_selection = ["tests/unit", "tests/component"]
```

- `uv run mutmut run`
  - does: mutates the source and runs the selected tests against each mutant
  - result: exit 0, 135 mutants: 72 killed, 25 survived, 38 with no tests. 4.3 s.
  - checked: 2026-11-26, sample, mutmut 3.8.1
- `uv run mutmut results`
  - does: lists mutants that weren't killed
  - result: exit 0, 25 `survived` and 38 `no tests`
  - checked: 2026-11-26, sample, mutmut 3.8.1
- `uv run mutmut show <mutant>`
  - does: prints one mutant as a diff
  - result: exit 0, `+        raise ValueError(None)`
  - checked: 2026-11-26, sample, mutmut 3.8.1
- `uv run --with mutmut==3.8.1 mutmut run '<package>.none*'`
  - does: writes every mutant to `mutants/` and runs none, so `results --all true` can list them for a sample
  - result: exit 1, `Filtered for specific mutants, but nothing matches`, then `results --all true` listed 19 mutants `not checked`
  - checked: 2026-12-01, fixture kiosk, a copy outside sut/, mutmut 3.8.1
- `python3 mutprep.py gen <copy> <targets.txt> <log dir> --secs 90 -- <copy>/.venv/bin/python`
  - does: sets `source_paths` to the targets' whole package and `only_mutate` to the targets, narrows the test selection, and generates each target alone under a cap. Runs no test. framer-recon-mutation uses it in place of `'<package>.none*'`, which goes on to run the tests for its stats
  - result: quantstats stats.py 2,326 mutants in 6 s, utils.py 748 in 1 s. With reports.py added, its generation passed a 45 s cap, was killed and read not measured, and utils.py still ran
  - checked: 2026-12-08, quantstats in the VM, a copy outside sut/, mutmut 3.8.1
- `uv run --with mutmut==3.8.1 mutmut run --max-children 2 <mutant name> ...`
  - does: runs only the named mutants, such as a seeded sample
  - result: exit 0, 19 mutants: 17 killed, 2 survived, 2 s
  - checked: 2026-12-01, fixture kiosk, mutmut 3.8.1
- `uv run --with mutmut==3.8.1 mutmut show <mutant> | mutants.sh hunkline <def line>`
  - does: gives the file line of the mutation. `show` numbers its hunk from the function's `def` line
  - result: exit 0, `@@ -1,6` on `format_cents` at line 6 printed 8, the mutated line
  - checked: 2026-12-01, fixture kiosk, mutmut 3.8.1

- `uv run --with mutmut==3.8.1 mutmut run <one mutant>` with `pytest_add_cli_args = ["--maxfail=999"]` in `[tool.mutmut]`
  - does: runs the clean baseline past its first failure, so one pass lists every test that fails under mutmut as `FAILED <id>` lines. Run it under `timeout 120` and read the `FAILED` lines from its log. Deselect them all with `--deselect=<id>` in `pytest_add_cli_args_test_selection`, and rerun until no `FAILED` line. Then delete the `--maxfail` line. Left in, it stalls mutmut's forced-fail check, which looks like a baseline that never ends. A test that fails only at mutmut's clean-test step, such as a time-of-day test, prints `Failed to run clean test` after `FAILED <id>`, so deselect it the same way
  - result: procrastinate unit tests, round 1 listed 2 failures (`test_FutureApp__shadowed_methods`, `test_caller_module_name`), round 2 none, 71 s for both rounds. With integration tests, 1 more at the clean-test step (`test_get_timestamp_no_since_not_within_delay`). Without the loop, one deselect a turn used 6 minutes and ran no mutant
  - checked: 2026-12-01, procrastinate in the VM, a copy outside sut/, mutmut 3.8.1
- `uv run --with mutmut==3.8.1 mutmut run --max-children 4 $(cat sample-*.txt)`
  - does: runs every sampled file in one call. Superseded by `skills/framer-recon/mutbatch.sh` (.123), which sizes batches to `MUTATION_BUDGET`
  - result: 71 mutants spread over 4 files. Unit tests only: 51 killed, 17 survived, 1 timeout, 2 no tests, 55 s. Unit and integration tests, `PGHOST` from `.framer/test.env`: 63 killed, 2 timeout, 6 survived, 90 s
  - checked: 2026-12-01, procrastinate in the VM, mutmut 3.8.1

- `bash mutsub.sh <tree> <work>`, then `set -a; . <tree>/.framer/logs/mutation/mutsub.env; set +a` before `mutmut run`
  - does: lets tests that run the SUT as a subprocess kill mutants and count in stats, with a hook outside `sut/`
  - result: a copy of sut-ci whose only tests run `tally` by name and with `python -m`. Without it, exit 1, `could not find any test case for any mutant`, 0 of 116 mutants run. With it, exit 0, 62 killed, 54 survived, 0 no tests, `.lower()` to `.upper()` killed by `test_count_by_name`. The same under `uv run --no-sync --with mutmut==3.8.1`, whose project venv lacks mutmut
  - checked: 2026-12-03, sut-ci fixture copy on the host, mutmut 3.8.1, Python 3.14

For a sampled run, add `timeout_multiplier = 3.0` and `timeout_constant =
10.0` to `[tool.mutmut]` in the copy. With the defaults, timeouts took most
of the time on a library whose worker tests sleep (step 1 of
testFramer-own.91, procrastinate, 2026-12-01). The same run needed git
pointed at the SUT history for hatch's version, and the suite's
order-dependent tests deselected with `pytest_add_cli_args`.

## Pitfalls

**With poetry added, every `devbox run` fails with a bare `exit status 1`.**
The poetry plugin's hook runs `poetry env use` in `DEVBOX_PYPROJECT_DIR`. It
defaults to the working repo root, which has no `pyproject.toml`, and
`--quiet` hides the error. Set `DEVBOX_PYPROJECT_DIR` to `$PWD/sut` first.
After the fact, fix `devbox.json` with a file edit, since devbox's own `jq`
can't run either. Checked 2026-11-26.

**Poetry puts its venv inside the SUT.** The plugin sets
`POETRY_VIRTUALENVS_IN_PROJECT=true`, so `sut/.venv` appears on every devbox
start. Check that the SUT's `.gitignore` covers it. Checked 2026-11-26.

**Don't run poetry through uvx.** `uvx poetry` built the SUT venv on a
uv-managed Python 3.14.6 from `~/.local/share/uv/python`, not devbox's
3.13. With `UV_PYTHON_PREFERENCE=only-system` it tried to install into the
read-only Nix store. Use devbox's poetry package. Checked 2026-11-26.

**Poetry won't resolve some tools under an open-ended `requires-python`.**
With `>=3.11`, `poetry add --group dev mutmut` exited 1 with `The current
project's supported Python range (>=3.14) is not compatible`. With
`>=3.11,<4.0` it resolved. That fix edits the SUT's `pyproject.toml`, so
it's Frank's call. Checked 2026-11-26.

**`poetry add` hung once.** It sat over 5 minutes with no CPU and open PyPI
connections. The retry finished in 4.5 s. Wrap it in `timeout 300`. Seen in
one of 11 `poetry add` calls on 2026-11-26.

**On the host, host tools leak into devbox.** `devbox run` keeps the host
PATH. Bare `pip` found the host's pip, and `uv run pytest` in a project
without pytest ran a host pytest 9.0.3. uv's docs say a `uv run` command
"can be provided by the project environment or exist outside of it". Use
`python -m pip` in the activated venv, or `devbox run --pure`. Checked
2026-11-26 on the host. The VM has no host tools, [claude] unverified.

**Changing devbox's Python leaves a stale venv.** The venv's `python` link
follows devbox's profile, so it switches interpreter and keeps the old
site-packages. After moving from 3.13 to 3.14, the activated venv failed
`import pytest`. Delete `<working dir>/.venv` after any version change, and
the next `devbox run` rebuilds it. Checked 2026-11-26.

**A SUT that needs a newer Python fails fast.** With
`UV_PYTHON_DOWNLOADS=never`, `uv sync` exits 2 with `A managed Python
download is available for Python >=3.14, but Python downloads are set to
'never'`. Add the matching `python@<version>`. Checked 2026-11-26 on the
host. The VM's flake doesn't enable nix-ld, and I suspect a uv-managed
Python wouldn't start there, [claude] unverified.

**Tool output dirties the tree.** `.coverage`, `coverage.json`,
`results.xml` and `mutants/` land in `sut/` and show in `git status`.
Hypothesis and pytest write a `.gitignore` into their own caches. Add the
four to the working repo's `.gitignore`. Checked 2026-11-26 in a git
worktree.

**A shared venv's editable install imports main's `sut/`.** An editable
install leaves a `.pth` path or a setuptools finder that names main's
checkout. In run 7 a worktree's `env.sh` used main's venv, so a break in the
worktree's `sut/` stayed green and `trace.sh kills` named no test.
`harness/run` now puts `$FRAMER_SUT/src` (src layout) or `$FRAMER_SUT`
first on `PYTHONPATH`, after every `env.sh`. That beats both install
styles, and a console script in the venv imports the tree's code, since
the child inherits `PYTHONPATH`. A test that starts a subprocess with its
own `env=` must copy `os.environ` into it. Another layout, such as poetry's
`from = "lib"`, needs `$FRAMER_SUT/lib` prepended in `env.sh`. Write
`test.env` and `env.sh` venv paths from `$FRAMER_ROOT`, since a worktree
has no venv. The runner also deletes `__pycache__/` under `sut/` and sets
`PYTHONDONTWRITEBYTECODE=1`. A same-size break reverted within a second
otherwise ran a stale `.pyc` in two gate runs. Checked 2026-12-03 in
`tests/harness.bats` (`.pth` and finder installs, flat and src layouts)
and a host run on fixture sut-ci. There a worktree break in
`tally/count.py` failed `python -m tally` tests and a test that runs
main's `.venv/bin/tally` by name.

**A test reads SUT files through `$FRAMER_SUT`, never `Path(__file__).parents[]`.**
Use `Path(os.environ["FRAMER_SUT"]) / "<path>"`. Wrap's mutation run copies
the code to `<copy>/mutants`, and `mutsub.sh --always` sets `FRAMER_SUT` to
the copy root. In run 7 a test read `parents[2]/sut/...` there, got
`TemplateNotFound`, and was deselected. Checked 2026-12-04 in the .118 host
smoke on fixture sut-ci.

**A message oracle asserts the words and the level.** For a logged message,
use `caplog`: run the call under `caplog.at_level(logging.WARNING)` and
check `(r.levelno, r.getMessage())` in `caplog.records`. With
`caplog.set_level(logging.INFO)`, a check on `caplog.text` alone passes
for the same words logged at info. For stderr in process, assert on `capsys.readouterr().err`.
Output a child process writes to the inherited stderr needs `capfd`. A
`subprocess.run(..., capture_output=True, text=True)` call gives
`.stderr` instead. Checked 2026-12-04 with pytest 9.2.0 on 4 sample tests,
all passed. A warning swapped for `log.info` left `caplog.records` empty
at WARNING, and a `caplog.text` check at INFO still passed.

**pytest-cov 7 dropped subprocess coverage.** E2E tests that start the SUT
as a subprocess record no data unless coverage.py has `patch =
["subprocess"]`. Checked 2026-11-26.

**mutmut only sees in-process calls.** Code that tests reach only through a
subprocess or a server thread shows as `no tests`, 38 of 135 mutants on
the sample. Select the unit and component tests with
`pytest_add_cli_args_test_selection`. Checked 2026-11-26. mutmut 3.8.1
puts `mutants/` on its own `sys.path` (`setup_source_paths`), never on
`PYTHONPATH`, so a console script imports the original. Its stats pass
keeps each test's trampoline hits in memory (`record_trampoline_hit`), so
a child's hits are lost. With CLI tests alone it stops with `could not
find any test case for any mutant`. The rig's `mutsub.sh` fixes the
subprocess case, below, including `python -m pkg`, which runs
`pkg/__main__.py` as module `__main__` and hid its mutants from mutmut's
switch (testFramer-own.173). A server in another process is still a blind
spot, [claude] unverified. Checked 2026-12-03, fixture sut-ci, mutmut 3.8.1.

**The ghostwriter's draft asserts nothing.** It only calls the function,
so it passes on a docstring the code breaks. On `tally.stats.shorten`, whose
docstring says the result is never longer than `limit`, the draft passed
while the code returned 13 characters for a limit of 10. Add the
docstring's claims as assertions before you trust it. The gate's floor
fails a test with none. Checked 2026-12-04.

**The ghostwriter's strategies are too wide.** For `split` it drew `people`
from `st.integers()`, which includes 0, so the draft fails with
`ValueError`. Narrow the strategies before trusting a failure. Checked
2026-11-26.

**Devbox sets `PYTHONHASHSEED=0`.** String hashing repeats on every run, so
set order does too. A bug that depends on set order can hide inside devbox.
Checked 2026-11-26.

**Current tools need Python 3.11.** coverage 7.17.5 and Hypothesis 6.170.17
declare `>=3.11` on PyPI. On a 3.10 SUT the resolver picks older releases.
Checked 2026-11-26 against PyPI metadata.

**Binary wheels work, so don't patch `LD_LIBRARY_PATH`.** numpy 2.5.5 and
pydantic-core imported under devbox's Python. Devbox's debug log says it
patches that Python, which I suspect is why. Checked 2026-11-26.

## Pre-warm

Run `check.sh` before the day. It fills the Nix store, the uv cache and the
poetry cache with the packages this profile uses. Then it installs once
from the uv cache with `--offline`.

- `profiles/samples/python/check.sh`
  - does: re-runs every record in this profile, from the testFramer root
  - result: exit 0, `== 0 unexpected`, about 3 minutes warm
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox install`
  - does: fills the Nix store with the sample's packages, run at the sample root
  - result: exit 0, `Finished installing packages.`, 43 ms warm
  - checked: 2026-11-26, sample, devbox 0.17.2
- `uv sync -q --locked --offline && uv run --offline pytest -q`
  - does: installs from the uv cache alone, in a fresh copy
  - result: exit 0, `20 passed in 3.37s`
  - checked: 2026-11-26, sample copy, uv 0.12.22

## Sources

- pytest, unittest support: https://docs.pytest.org/en/stable/how-to/unittest.html (read 2026-11-26)
- pytest docs: https://docs.pytest.org/en/stable/ (link checked 2026-11-26)
- pytest-cov 7.0 changelog: https://pytest-cov.readthedocs.io/en/latest/changelog.html (read 2026-11-26)
- coverage.py config, `patch` and `core`: https://coverage.readthedocs.io/en/latest/config.html (read 2026-11-26)
- Hypothesis pytest plugin and ghostwriter: https://hypothesis.readthedocs.io/en/latest/reference/integrations.html (read 2026-11-26)
- Hypothesis database setting: https://hypothesis.readthedocs.io/en/latest/reference/api.html (read 2026-11-26)
- mutmut docs: https://mutmut.readthedocs.io/en/latest/ (read 2026-11-26)
- mutmut history, 3.4 to 3.8.1: https://github.com/boxed/mutmut/blob/main/HISTORY.rst (read 2026-11-26)
- httpx: https://www.python-httpx.org/ (link checked 2026-11-26)
- unittest.mock: https://docs.python.org/3/library/unittest.mock.html (link checked 2026-11-26)
- uv environment variables: https://docs.astral.sh/uv/reference/environment/ (read 2026-11-26)
- uv run: https://docs.astral.sh/uv/concepts/projects/run/ (read 2026-11-26)
- pip install `--group`: https://pip.pypa.io/en/stable/cli/pip_install/ (read 2026-11-26)
- poetry dependency groups: https://python-poetry.org/docs/managing-dependencies/ (link checked 2026-11-26)
- devbox Python plugin source: https://github.com/jetify-com/devbox/blob/main/plugins/python.json (read 2026-11-26)
- devbox poetry plugin source: https://github.com/jetify-com/devbox/blob/main/plugins/poetry.json (read 2026-11-26)
- FastAPI testing: https://fastapi.tiangolo.com/tutorial/testing/ (link checked 2026-11-26)
- Flask testing: https://flask.palletsprojects.com/en/stable/testing/ (link checked 2026-11-26)
- Django test tools: https://docs.djangoproject.com/en/stable/topics/testing/tools/ (link checked 2026-11-26)
- PyPI JSON metadata for versions: https://pypi.org/pypi/<package>/json (read 2026-11-26)
