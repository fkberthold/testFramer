STATUS: done
UPDATED: 19:18
LINE: SUT SHAPE: library: Python, one package bond_pricing (public function API), no stores, optional externals scipy and isda_daycounters
---
Size: 16 tracked files, 3187 lines. 9 .py, 3 .md, 1 .yaml, 1 .txt, 1 .toml.

Layout:
- sut/bond_pricing/ (6 modules plus __init__.py)
- sut/docs/ (Sphinx with myst: conf.py, index.md, requirements.txt)
- sut/pyproject.toml, sut/setup.py, sut/.readthedocs.yaml, README.md, CHANGELOG.md

Setup corners:
- No scripts, Makefile, compose, Dockerfile, devcontainer or version pin files.
- sut/setup.py:5-8 builds install_requires at install time: numpy, pandas, and scipy
  unless env var `no_scipy` is set. pyproject.toml marks dependencies dynamic.
- requires-python ">= 3.0" (pyproject.toml). RTD pins Python 3.12 (.readthedocs.yaml).
- isda_daycounters is not a declared dependency. simple_bonds.py:478
  `_import_isda_daycounters` imports it, with fallback to `_make_simple_day_counter`
  (ACT/365) at :502. The rig puts it on the import path via
  .claude/skills/framer-run/sutpath.py (commit f703628, testFramer-qkr).
- Finding: two runtime modes switch on optional imports (scipy vs
  no_scipy_workarounds.my_irr, isda_daycounters vs simple ACT/365). Test both.

CI: none. No .github, gitlab, circleci or similar. Only ReadTheDocs build.
Tests: no test files tracked. Docstrings carry examples (rig ran ISDA doctests).

Docs: sut/README.md, sut/CHANGELOG.md, sut/docs/index.md, sut/docs/conf.py.

Entry points: sut/bond_pricing/__init__.py re-exports the public API.
- simple_bonds.py: bond_price_breakup, bond_price, bond_duration, bond_yield, bond_coupon_periods
- present_value.py: pvaf, fvaf, npv, irr, equiv_rate, duration, annuity_* (6)
- zero_curve_bond_price.py: par_yld_to_zero, zero_to_par, nelson_siegel_zero_rate,
  make_zero_price_fun, zero_curve_bond_price(_breakup), zero_curve_bond_duration,
  static_zero_spread, interpolate
- key_rates.py: key_rate_shift, make_KRS, standard_krs_points, key_rate_shifted_zero_curve
- utils.py: newton_wrapper, edate, dict_to_dataframe
- no_scipy_workarounds.py: no_scipy, my_irr, bracket_root, bisection
No CLI, no server.

Parts: one importable library. No processes, no stores. Externals are libraries
only: numpy, pandas, scipy (optional), isda_daycounters (optional, undeclared).

History: 24 commits. Last: a8b753c "version 1.0.1 fixes #11", db17cf4 "1.0.0 fixes
#8 #9 #10", 8e04fd0 "Numpy 2.0 compatibility", 589fc01 "Corrected bug in coupon
date calculation".
Hot spots (hotspots.tsv): 1 setup.py, 2 simple_bonds.py, 3 zero_curve_bond_price.py,
4 present_value.py, 5 key_rates.py, 6 no_scipy_workarounds.py, 7 utils.py.
