STATUS: done
UPDATED: 19:19
LINE: EXISTING: 0 test files, 29 doctests (72 examples) in 5 modules, pytest --doctest-modules, unit. 29 passed, 0 failed, 0 fixed
---
DOCTESTS: 72 examples in 5 modules of bond_pricing, no test files, and nothing in the project runs them
Command: uv run --no-sync --with pytest pytest -q --doctest-modules bond_pricing (doctests.sh, the package's doctests)
No CI workflows, no property-based or browser tools in use. No git calls in tests.
Run: 1 | full | exit 0 | 2s | .framer/logs/tests-run-1.log
Runner: uv 0.13.10 from .devbox, python 3.13.18 (.venv)
git status sut/: untracked sut/bond_pricing.egg-info/ and sut/bond_pricing/__pycache__/ (framer-recon cleans up)
Ran: 29 (29 passed, 0 failed, 0 errors, 0 skipped)
Coverage: .framer/logs/coverage/coverage.json from run 1
Holes: no_scipy_workarounds.py 12% covered, key_rates.py 54%. No separate test files anywhere.
