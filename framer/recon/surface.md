STATUS: done
UPDATED: 19:18
LINE: LAYERS LIVE: e2e yes / api no (0 routes) / component yes / unit yes
---
Shape: pure Python library. No server, no routes, no API spec, no auth, no data store.

e2e (public API, sut/bond_pricing/__init__.py exports):
- simple_bonds: bond_price, bond_price_breakup, bond_duration, bond_yield
- present_value: pvaf, fvaf, npv, irr, equiv_rate, duration, annuity_pv, annuity_fv,
  annuity_instalment, annuity_instalment_breakup, annuity_periods, annuity_rate
- zero_curve_bond_price: par_yld_to_zero, zero_to_par, nelson_siegel_zero_rate,
  make_zero_price_fun, zero_curve_bond_price(_breakup), zero_curve_bond_duration,
  static_zero_spread
- key_rates: key_rate_shift, make_KRS, standard_krs_points, key_rate_shifted_zero_curve
- utils: newton_wrapper, edate. no_scipy_workarounds: my_irr, no_scipy
All functions are numpy-vectorized, so scalar and array inputs are both surface.

api: none. Auth: none. Data: none (reads args only, writes nothing).

Externals and optional deps (seams to toggle, not network stubs):
- isda_daycounters: sut/bond_pricing/simple_bonds.py:478 _import_isda_daycounters,
  fallback _make_simple_day_counter at :502 (ACT/365 'simple', warns). Selected at :534 on import.
  Both modes need tests: ISDA daycounts in scope (commit f703628), and the fallback.
- scipy optional: utils.py:43 scipy.optimize.newton, fallback my_irr
  (no_scipy_workarounds.py:28, bracket_root :58, bisection :87).
  zero_curve_bond_price.py:566 scipy CubicSpline in interpolate().
- pandas: utils.py dict_to_dataframe (return_dataframe paths).
No outbound HTTP, mail, queues or cloud.

component seams: daycounter dict chosen at import time (simple_bonds.py:534),
zero_price_fn callables passed into zero_curve_* and static_zero_spread,
newton_wrapper solver switch (scipy vs my_irr).

unit (pure logic): utils.edate/_edate_0, _bond_coupon_periods_0 (simple_bonds.py:26),
pvaf/fvaf, equiv_rate, nelson_siegel_zero_rate, interpolate, _mat_sequence (key_rates.py:11),
bisection, bracket_root.

Existing tests: no test files in sut. Doctests only: present_value 31, simple_bonds 16,
zero_curve_bond_price 16, utils 5, key_rates 4, no_scipy_workarounds 0.

Cleanup: not needed. The SUT persists nothing.

Holes: no_scipy_workarounds (my_irr, bracket_root, bisection) has no doctest.
Holes: no test of isda vs simple daycount modes. No test of the no-scipy fallback paths.
