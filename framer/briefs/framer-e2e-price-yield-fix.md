# Brief: framer-e2e-price-yield-fix
Proves: bond_yield of the price bond_price gives returns the input yield, for each freq, in years mode and ISDA date mode, yield 0 and on-coupon settles included. This fix only drops test_docstring_pair_round_trips.
Oracle: inv-1, doc-14: the price to yield round trip holds
Break: sut/bond_pricing/simple_bonds.py:421 the solver targets price * 1.001 instead of price
Fails: test_yield_of_the_price_is_the_input_yield
Message: AssertionError: ({'cpn': 0.0, 'mat': 0.25, 'freq': 1}, -0.005, -0.008970069865229607)
Pattern: harness/e2e/test_pattern.py
Key lines:
- harness/e2e/test_price_yield.py:32 the round trip, within 1e-6 in yield
- harness/e2e/test_price_yield.py:35 strict xfail for the pvaf bug, kept
Guesses:
- the bead's Proof break, the accrued sign at simple_bonds.py:258, leaves the round trip green, since bond_yield inverts the same bond_price. Red log .framer/logs/framer-e2e-price-yield-fix-red.log shows it. Only the dropped doc-14 pair caught it, and test_bond_yield_documented_example still does [claude]
