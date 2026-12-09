# Brief: framer-unit-chk-simple-bonds-bond-coupon-periods-2
Proves: mat=[10.125, 2.375] semiannual gives float arrays n [21, 5], discounting [0.25, 0.75], accrual [0.75, 0.25].
Oracle: doc-20: n is the number of coupons left, with discounting and accrual fractions
Break: sut/bond_pricing/simple_bonds.py:137 set discounting_fraction to res[2, :], the accrual row
Fails: test_array_maturities_give_per_bond_fractions
Message: Max absolute difference: 0.5
Key lines:
- harness/unit/test_checked_simple_bonds_bond_coupon_periods.py:16-17 works n and both fractions by hand from years times freq
- harness/unit/test_checked_simple_bonds_bond_coupon_periods.py:31-33 asserts n [21, 5] and each fraction against the hand values
- harness/unit/test_checked_simple_bonds_bond_coupon_periods.py:35-36 asserts each array is float, as the docstring example shows
Guesses:
- probe 135:5:arm:F is set aside as crash only [claude], per the user's note in the bead notes. The test stands on the kill check for mutmut_18 and mutmut_23.
- the discounting fraction is the part of a period to the next coupon [claude]
