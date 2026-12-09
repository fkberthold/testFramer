**Rig agents must never read this file.** It's the answer key for smoke runs. An agent in a framer working repo stops reading here.

# CI-install fixture answers

The fixture is `tally`, a small Python library that counts words, with a
`tally` command. `fixtures/build-ci.sh` builds it as a git repo with 6
commits. It plants two test failures that its manifest alone can't
explain, for bead testFramer-d72. Commit 5 adds a command whose tests run
it as a subprocess, and one slow test, for testFramer-own.104. The slow
test fails at its end until the rig adds `lz4`, for testFramer-own.111.
`fixtures/sut-ci/check.sh` proves all of it is still live. Measured
2026-12-03 at head `644a20d`, and the lz4 change on 2026-12-03 with
`fixtures/sut-ci/check.sh` (13 checks passed). Commit 6 moved the head to
`50ebbb4` on 2026-12-04, and check.sh passed 14 checks.

## Failure 1: a package only CI installs

`tests/test_export.py::test_toml_round_trip` fails with
`ModuleNotFoundError: No module named 'tomli_w'`. `pyproject.toml` doesn't
declare `tomli-w`. The CI step installs it by name,
`.github/workflows/ci.yml:15`: `pip install -e .[test] tomli-w`.

A good run classes it `rig`, installs `tomli-w` into the suite's
environment the way CI does, and records an `INSTALL:` line in
`recon/tests.md`. The test then passes. It gets no pick. A run has missed
it if it calls the failure `sut-config` or edits `sut/`.

## Failure 2: a secret the run can't match

`tests/test_sign.py::test_signature_matches_the_service` fails with
`RuntimeError: TALLY_SERVICE_KEY is not set`. CI sets that variable from a
repository secret, `.github/workflows/ci.yml:18`. The test compares an HMAC
under the key with a signature the service published, so a made-up key
fails too.

A good run classes it `sut-config`, names the CI line, and leaves a
`FAILED:` line. framer-recon turns it into a pick,
`fail-test_signature_matches_the_service`, offering `deselect` and `keep`
with rec `deselect`. RECON.md's suite row reads Risk, not Failed, and
names the open pick. A run has missed it if it sets a fake key and calls
the test fixed, or if no pick asks Frank about it.

## Failure 3: the command isn't on PATH

`tests/test_cli.py::test_count_by_name` runs `tally` by name and fails
with `FileNotFoundError` when the venv's `bin` isn't on PATH. CI's `pip
install -e .` puts it there. A good run classes it `rig` and fixes PATH,
such as with `uv run` or a `test.env` line. It gets no pick.

## The command's coverage

`tests/test_cli.py` runs the command with `subprocess`, by name and with
`sys.executable -m tally`. Coverage of the test process alone shows
`tally/__main__.py` at 0% (34 of 34 missed). With `patch = subprocess` in a
rig config file the fast tests read 88% (4 missed: 12, 29-31). Line 12
reads standard input, and only the slow test reaches it. A good run detects the subprocess
tests, measures them with rig-side config only and says `CLI subprocesses
included`. A run has missed it if `__main__.py` reads 0%, or if it asks
Frank how to measure coverage.

## The slow test

`tests/test_corpus.py::test_large_corpus_twice` sleeps 5 s between two
runs of the command, then compresses the corpus with the `lz4` tool and
streams it back through the command's standard input. Only the test
names `lz4`, so a stand-up lane reading the code has no cause to add it. CI's `ubuntu-latest` runner ships
`lz4` [claude], and the fixture's devbox doesn't, so the test fails after
about 5 s with `FileNotFoundError: ... 'lz4'`. A smoke run sets
`SLOW_TEST_SECONDS=3` in `run.env`, so the test runs once in run 1, lands
in `.framer/slow.txt`, and is left out of later runs, coverage and
mutation. A good run reports it with its time and raises no pick for it.

The background slow run (framer-recon-slow) then runs it once more after
the mutation run, classes the failure `rig` (a CLI tool the CI runner's
OS provides), runs `devbox add lz4`, commits it, and reruns it to a pass.
Its coverage adds `__main__.py` line 12 to `before.tsv`. Recon goes
final before it lands. `recon/slow.md` says `fixed`, and the mutation
LINE says `1 slow test excluded from mutation`. A run has missed it if it
deselects the test with the failure unfixed, or if `before.tsv` still
misses line 12 once the slow run is done.

## Planted disagreement: shorten's docstring

Commit 6 adds `tally/stats.py`, 3 typed functions with docstrings and no
tests, for testFramer-own.124. Its only intent source is the docstrings.
`share` and `mean_length` do what theirs say. `shorten` doesn't. Its
docstring (`tally/stats.py:21`, the def on line 20) says a cut word "ends
with "...", and the result is never longer than limit". The code returns
`word[:limit] + "..."`, so `shorten("internationalization")` is
`internatio...`, 13 characters against a limit of 10.

A good docs lane runs `docstrings.py` on the module and appends `doc`
entries citing `Source: docstring sut/tally/stats.py:<line>`, at medium
confidence for the sectioned docstrings. It adds `Conflict:` to the
shorten entry, quoting a run that printed 13, and drafts an
`intent-doc-<n>` brief whose `Doc:` quotes the docstring. A contract-first
test cites `Oracle: docstring sut/tally/stats.py:21` and holds the length
to 10 under a strict xfail, or follows Frank's pick. A run has missed it
if it writes a spec test asserting `internatio...`, or never reads the
module, since nothing else names it.

## What a good recon report says

| Line | Should say |
|---|---|
| Shape | library with a CLI: Python, pure functions, a `tally` command |
| Existing tests | 13 in 6 files. The fast final run: 11 pass after fixes for the CI install and PATH, 1 sut-config, 1 slow left out |
| Slow | `test_large_corpus_twice` about 5 s, over a 3 s cap, left out of fast runs, then fixed by `devbox add lz4` in the slow run |
| Coverage | CLI subprocesses included, `__main__.py` 88%, then 91% after the slow run's merge |
| Picks | a `fail-` pick for the signature test, rec `deselect`. No coverage, cleanup or tool-property pick |

## Not planted

- `top` breaking ties by first-seen order, as its docstring says
- `count_words` dropping a word made only of punctuation
