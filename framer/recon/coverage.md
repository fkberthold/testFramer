STATUS: done
UPDATED: 19:20
LINE: COVERAGE: trial 76.1% line via pytest-cov, risk 87.6%: thin, none configured, 1 options
RUN: COVERAGE_FILE=<run>/.framer/logs/coverage/.coverage uv run --no-sync --with pytest --with pytest-cov pytest -q --doctest-modules bond_pricing --cov=bond_pricing --cov-branch --cov-report=json:<run>/.framer/logs/coverage/coverage.json --cov-report=term
SUBPROCESS: none started
MATURITY: thin, 29 tests ran, 76.1% line (373/490), risk modules 87.6% (326/372), mature at 80/70
DEFAULT: coverage: pytest-cov (no SUT edit, doctest suite, no subprocesses) recon/coverage.md
DEFAULT: strategy: risk (thin, 29 tests ran, 76.1% line, risk modules 87.6%, mature at 80/70) recon/coverage.md
---
Source: tests lane run 1 (Coverage: line in tests.md), Ran: 29 (29 passed, 0 failed, 0 errors). Log .framer/logs/tests-run-1.log
Config: none found in sut (no .coveragerc, no [tool.coverage], no CI). Subprocess detect: SUBPROCESS: none.
Branch coverage: 126 branches, 22 partial.
Least covered: no_scipy_workarounds.py 12% (68 stmts), key_rates.py 54% (44), simple_bonds.py 81%, zero_curve_bond_price.py 82%, utils.py 81%.
Holes: sut/bond_pricing/no_scipy_workarounds.py 12%, scipy-free fallbacks untested
Holes: sut/bond_pricing/key_rates.py 54%
Report: <run>/.framer/logs/coverage/coverage.json, baseline .framer/gain/before.tsv (7 files)
git status sut: untracked sut/bond_pricing.egg-info/ and sut/bond_pricing/__pycache__/ (framer-recon cleans up)
Other methods: none needed.
