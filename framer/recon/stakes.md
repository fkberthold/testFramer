STATUS: done
UPDATED: 19:18
LINE: STAKES: [user] Every pricing, yield, duration and annuity function has a test that checks its value against Excel's function or a standard closed form. Then bond price and yield math in simple_bonds.py [claude]
RISK: sut/bond_pricing/simple_bonds.py, sut/bond_pricing/present_value.py, sut/bond_pricing/zero_curve_bond_price.py, sut/bond_pricing/utils.py
---
User's stakes:
- [user] Every pricing, yield, duration and annuity function has a test that checks its value against Excel's function or a standard closed form.
- [user] Round trips hold: price to yield and back, par to zero and back, NPV to IRR, and rate conversions.
- [user] Edge cases like zero and negative rates, perpetuities, immediate-start annuities, zero-coupon bonds and settlement on a coupon date give a clear answer or a clear error, never a wrong number.
- [user] Every decision path in the core math is checked by a test that would fail if it went the other way.

Purpose [claude]: a library of bond pricing functions plus basic NPV/IRR functions, valuing bonds by YTM or a zero curve. Source: sut/README.md, Overview.

No money moves here. No auth, no I/O, no side effects. The cost of failure is a silent wrong number that a user trades or reports on. [claude]

Top areas by blast radius [claude]:
1. Bond price, yield, accrued interest, duration. sut/bond_pricing/simple_bonds.py. Most used API. A wrong price or YTM is silent. 3 fix commits, churn 6 (hotspots rank 2). Date mode and daycount via isda_daycounters live here too.
2. NPV, IRR, annuities, rate conversion. sut/bond_pricing/present_value.py. Feeds the bond functions. Root finding can miss or pick a wrong root. 2 fixes, churn 5.
3. Zero curve pricing and construction (par_yld_to_zero, zero_to_par, Nelson Siegel, spline). sut/bond_pricing/zero_curve_bond_price.py. 2 fixes, churn 7.
4. Shared helpers, date and daycount handling. sut/bond_pricing/utils.py. Churn 4, no fixes. key_rates.py and no_scipy_workarounds.py are lower (1 fix each).
setup.py tops hotspots but is packaging, not math.

Proposed happy path [claude]: price a 7 year 3.5% semiannual bond at 3.65% YTM with bond_price, check against the closed form, then feed the price to bond_yield and get 3.65% back.

Holes: no test files exist anywhere under sut/. Every area above is untested.
Holes: date mode with isda_daycounters, settlement on a coupon date, no test.
Holes: IRR root finding and no-scipy fallback, no test.
