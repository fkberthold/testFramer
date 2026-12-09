# Brief: framer-unit-chk-zero-curve-bond-price-zero-to-par-2
Proves: zero_to_par turns zero prices into par yields freq(1 - P_n)/sum(P_1..P_n), and ignores zero_yields when prices are given.
Oracle: doc-24, the docstring of zero_to_par, with the par yield definition computed in the test
Break: sut/bond_pricing/zero_curve_bond_price.py:119 return None at the top of the body
Fails: test_zero_prices_give_par_yields_and_ignore_yields
Message: AssertionError
Key lines:
- harness/unit/test_checked_zero_curve_bond_price_zero_to_par.py:7-9 par yield helper, independent of the SUT
- harness/unit/test_checked_zero_curve_bond_price_zero_to_par.py:22-24 asserts a value and the par yields from the prices
Guesses:
- [claude] probe 119:5:arm:T is set aside as crash only, see the user's note in the bead notes
