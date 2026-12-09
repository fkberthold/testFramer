STATUS: done
UPDATED: 19:22
LINE: MUTATION: 1380/1937 killed (71.2%), meaningful 349/548 (63.7%), in 6 files, 361 survive (361 behavior, 53 wording-only, 0 likely equivalent), mutmut 3.8.1, 1990 of 1990 fit in 10 min at 0.25 s each
---
Started: 1796843910
Tool: mutmut 3.8.1, no SUT config, so the python profile's candidate. Copy: logs/mutation/work with .venv (uv, pip install -e . plus mutmut, pytest).
Config: [tool.mutmut] source_paths bond_pricing, selection "--doctest-modules bond_pricing" (the tests lane's Command), timeout_multiplier 3.
Targets (mutants.sh targets): setup.py (0 mutants), simple_bonds, zero_curve_bond_price, present_value, utils, key_rates, no_scipy_workarounds. 1990 mutants generated, queue 1990, all run in 2 batches (batches.txt: 20 in 5 s, 1970 in 57 s), 4 children, one call to deselect-loop, 1 round, deselect.txt empty.
Subprocess: SUBPROCESS: none, no hook. No slow test. Nothing left out of generation.
Per file (sampled/killed/survived/no-tests): key_rates 138/75/41/22, utils 57/40/17/0, simple_bonds 453/335/96/22, no_scipy_workarounds 152/0/0/152, zero_curve_bond_price 491/412/79/0, present_value 646/518/128/0.
Finding: no_scipy_workarounds.py has no doctest reaching it, so all 152 of its mutants read no-tests and the score leaves them out of killed and survived counts as scored by mutants.sh.
Checked: sut/bond_pricing/key_rates.py:47 names the line with krs_points[-1].
Only doctests exist, so survivors are values the 72 doctest examples never compare.
sut/ status shows untracked sut/bond_pricing.egg-info/ and __pycache__/ from the stand-up and test lanes, no tracked change.
