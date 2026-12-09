# Brief: framer-unit-chk-simple-bonds-bond-coupon-periods-0
Proves: _bond_coupon_periods_0 returns the documented five tuple, counts coupons back from maturity, names an unknown daycount, and accrues 1.0 over a full 30/360 period.
Oracle: doc-19: "Unvectorized form of bond_coupon_periods", with the bond_coupon_periods docstring example and the 30/360 definition
Break: sut/bond_pricing/simple_bonds.py:32 return 0 at the top of the function
Fails: test_dated_example_gives_the_documented_five_tuple
Message: FAILED harness/unit/test_checked_simple_bonds_bond_coupon_periods_0.py::test_dated_example_gives_the_documented_five_tuple
Pattern: none
Key lines:
- harness/unit/test_checked_simple_bonds_bond_coupon_periods_0.py:27-29 asserts n 20, discounting 0.6 and accrual 0.4
- harness/unit/test_checked_simple_bonds_bond_coupon_periods_0.py:48-50 asserts count and dates against coupons listed in the test
- harness/unit/test_checked_simple_bonds_bond_coupon_periods_0.py:53 strict xfail, doc-19 real bug at simple_bonds.py:68
- harness/unit/test_checked_simple_bonds_bond_coupon_periods_0.py:66 asserts accrual 1.0 by 30/360, per the user's note on the bead
- harness/unit/test_checked_simple_bonds_bond_coupon_periods_0.py:69 unknown daycount raises AssertionError naming it, characterization (char-3)
Guesses:
- probes 32:5:arm:F and 49:9:arm:T set aside as crash only [claude], per the user's note on the bead
