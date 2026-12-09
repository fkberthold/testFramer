# Brief: framer-unit-chk-zero-curve-bond-price-par-yld-to-zero
Proves: a default call of par_yld_to_zero returns a dict of annual zeros that reprice each par bond to par.
Oracle: doc-15, inv-4: zeros bootstrapped from par yields reprice the par bonds, computed in the test
Break: sut/bond_pricing/zero_curve_bond_price.py:10 changed default freq=1 to freq=2
Fails: test_defaults_give_annual_zeros_as_a_dict
Message: comparison failed. Mismatched elements: 3 / 3:
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/checked_zero-curve-bond-price-par-yld-to-zero/test_par_yld_to_zero_defaults.py:13 independent par bond bootstrap, Z_n = (1 - c sum Z) / (1 + c)
- harness/unit/checked_zero-curve-bond-price-par-yld-to-zero/test_par_yld_to_zero_defaults.py:27-28 asserts a dict with the three documented keys
- harness/unit/checked_zero-curve-bond-price-par-yld-to-zero/test_par_yld_to_zero_defaults.py:30-32 asserts zero prices and annual zero yields match the bootstrap
Guesses:
- freq=1 means annual coupons and annual compounding, as the docstring says [claude]
