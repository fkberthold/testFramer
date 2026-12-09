# Brief: framer-e2e-price-yield
Proves: bond_yield of the price bond_price gives returns the input yield, for each freq, in years mode and ISDA date mode, yield 0 and on-coupon settles included.
Oracle: inv-1, doc-14: the price to yield round trip holds, and bond_yield(mat=10.25, cpn=0.08, price=93.37, freq=2) is 0.09000592
Break: sut/bond_pricing/simple_bonds.py:258 clean = dirty + accrued, the accrued-interest sign flipped
Fails: test_docstring_pair_round_trips
Message: assert 0.096526
Pattern: harness/e2e/test_pattern.py
Key lines:
- harness/e2e/test_price_yield.py:14 yields in (0, 1e-6) are left to the xfail test
- harness/e2e/test_price_yield.py:32 the round trip, within 1e-6 in yield
- harness/e2e/test_price_yield.py:42 the doc-14 pair
- harness/e2e/test_price_yield.py:45 strict xfail for the pvaf bug
- harness/e2e/test_price_yield.py:55 yield 1e-12 must round trip
Guesses:
- a yield tolerance of 1e-6 (0.01 bp) is close enough for a round trip [claude]
- bond_yield gets guess=0.0. Guess 0.1 returns nan on a long zero-coupon bond at -0.5%, which doc-14 allows [claude]
- the sign break leaves the round trip green, since bond_yield inverts the same bond_price. The bead's Proof expected hypothesis to catch it. Only the doc-14 pair does [claude]
