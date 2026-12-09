STATUS: done
UPDATED: 19:18
LINE: TOOLS: e2e hypothesis default / api none (library, no HTTP) / component pytest default / unit pytest default
DEFAULT: tool-unit: pytest (python.md Fits when "any Python SUT", 12 tests 0.29 s, SUT has no runner) python.md Candidates
DEFAULT: tool-component: pytest (python.md Fits when "a module with collaborators faked in process", 4 tests 0.16 s, no new packages) python.md Candidates
DEFAULT: tool-e2e: hypothesis (python.md Property row "pure functions with invariants. The top layer for a library", 0.17 s) python.md Candidates
DEFAULT: tool-property: hypothesis (no property tool in SUT, pure pricing math with invariants such as price/YTM round trips) python.md Candidates
---
Profiles matched: python.md only (signals `sut/pyproject.toml`, `sut/setup.py`). No other language in `git ls-files sut`.

Existing tools: none. No tests, no `conftest.py`, no `[tool.pytest.ini_options]`, no tox/nox, no CI workflow, no coverage or hypothesis config. All profile candidates stay open.

Build: setuptools, pip project (no lock). `setup.py` declares numpy, pandas, and scipy unless env `no_scipy` is set. `requires-python = ">= 3.0"`.

Layers from SHAPE (library, no server, no console script):
- e2e: top of pyramid is a property test over the public API. Candidates: Hypothesis (picked), pytest example tests over the public API.
- api: not live.
- component: pytest with monkeypatch/unittest.mock. Candidate scipy vs `no_scipy_workarounds.py` path is a natural component seam.
- unit: pytest (also runs unittest.TestCase).
- coverage: pytest-cov or coverage.py (coverage lane owns this).
- mutation: mutmut. chaos: unittest.mock side_effect.

Run check (19:18): `devbox run -q -c ROOT -- 'cd sut && command -v python && python --version && python -m pytest --version'` printed `/run/current-system/sw/bin/python`, `Python 3.14.10`, `No module named pytest`.
Finding: the devbox shell resolves `python` to the host copy at /run/current-system/sw/bin, not a devbox package. Standup should add a Python to devbox.json. pytest is not installed yet.
