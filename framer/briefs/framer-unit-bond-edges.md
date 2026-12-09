# Brief: framer-unit-bond-edges
Proves: a coupon-date settle gives accrued 0, bond_yield gives 0.09000592 or nan, coupon dates need a settle, and zero-yield duration is the cash-weighted mean time.
Oracle: doc-13, doc-14, doc-27, char-1
Break: sut/bond_pricing/simple_bonds.py:68 set the ex-interest comparison to != 1
Fails: test_coupon_date_settle_has_zero_accrued
Message: assert -8.0 == 0.0
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_bond_edges.py:27-28 accrued 0, clean equals the 10 coupon hand formula
- harness/unit/test_bond_edges.py:40 documented yield 0.09000592
- harness/unit/test_bond_edges.py:53-54 price 0 gives nan
- harness/unit/test_bond_edges.py:69-70 coupon dates None without settle, dated with it
- harness/unit/test_bond_edges.py:87-88 strict xfail, duration is sum(t*cf)/sum(cf) at yield 0
Guesses:
- a price of 0 has no yield, so the root finder must fail [claude]
- duration is in years, as the docstring examples show [claude]
- the bead says stake 5, but the edge-case stake is line 3 of stakes.md, so tests cite stake 3 [claude]
