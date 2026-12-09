# Brief: framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr
Proves: zero_curve_bond_price_breakup prices as discounted cash flows, as a dict by default and as a DataFrame on request.
Oracle: doc-21: dict or DataFrame, dirty: dirty price of the bond
Break: sut/bond_pricing/zero_curve_bond_price.py:365 returned the dict instead of dict_to_dataframe(result)
Fails: test_return_dataframe_gives_the_same_prices
Message: AssertionError: assert False
Key lines:
- harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr.py:23-26 defaults (cpn 0, mat 1) give dirty and clean of 100 P(1), accrued 0
- harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr.py:40-45 return_dataframe=True gives a DataFrame with 10 P(1) + 110 P(2)
Guesses:
- the expected price is the textbook sum of cash flows times zero prices, which doc-21 names but does not compute [claude]
- probe 343:5:fn:none is set aside, crash only. See the user's note in the bead notes [claude]
