# Brief: framer-unit-chk-simple-bonds-bond-price
Proves: bond_price returns the docstring's 93.37373582 in years mode, and comp_freq and redeem move the price as the discounted cash flow formula says.
Oracle: doc-11
Break: sut/bond_pricing/simple_bonds.py:320 made bond_price return None
Fails: test_docstring_years_mode_example
Message: assert None is not None
Pattern: harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr_2.py
Key lines:
- harness/unit/test_checked_simple_bonds_bond_price.py:10-12 dcf_price, the textbook formula with comp_freq converted to freq
- harness/unit/test_checked_simple_bonds_bond_price.py:24-25 asserts the docstring value 93.37373582
- harness/unit/test_checked_simple_bonds_bond_price.py:38-40 asserts comp_freq=1 and redeem=105 reach the price
Guesses:
- the yield is quoted at comp_freq and converted to the freq period rate, the usual convention [claude]
- the doc-11 date mode value is left out, since its daycount conflict is still open [claude]
