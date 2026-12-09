# Brief: framer-unit-chk-simple-bonds-bond-coupon-periods
Proves: bond_coupon_periods returns a DataFrame on request, keeps its 1 year semiannual defaults, and a named actual/365 daycount gives 72/365 x 2 and 110/365 x 2.
Oracle: doc-20, doc-19
Break: sut/bond_pricing/simple_bonds.py:147 changed if return_dataframe to if False
Fails: test_dataframe_form_holds_the_documented_dated_example
Message: AssertionError: assert False
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/checked_simple-bonds-bond-coupon-periods/test_bond_coupon_periods.py:21-23 DataFrame row holds n 20, fractions 0.6 and 0.4, coupon dates
- harness/unit/checked_simple-bonds-bond-coupon-periods/test_bond_coupon_periods.py:37 defaults give n == 1 x 2
- harness/unit/checked_simple-bonds-bond-coupon-periods/test_bond_coupon_periods.py:51-53 unvectorized defaults and the 10.125 year case
- harness/unit/checked_simple-bonds-bond-coupon-periods/test_bond_coupon_periods.py:69-70 actual/365 fractions, day counts worked by hand
Guesses:
- User's "daycount simple" case maps to the key actual/365, since isda_daycounters has no 'simple' key and the module doc calls simple counting ACT/365 [claude]
