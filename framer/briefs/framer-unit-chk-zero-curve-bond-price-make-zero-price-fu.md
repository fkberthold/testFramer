# Brief: framer-unit-chk-zero-curve-bond-price-make-zero-price-fu
Proves: make_zero_price_fun returns a function whose zero prices match the docstring example, a flat 5 pct yield and Nelson Siegel rates.
Oracle: doc-18: returns a function that takes a maturity and returns its zero price
Break: sut/bond_pricing/zero_curve_bond_price.py:235 changed min(t) != 0 to min(t) != 1
Fails: test_par_at_knots_gives_the_docstring_zero_prices
Message: AssertionError: assert ['A knot poin...recommended.'] == []
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py:24-25 build() turns a raise into a value, so the callable assert catches it
- harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py:40-41 docstring example prices to 8 places, and no warning at a zero knot
- harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py:56 flat 0.05 prices equal 1.05**-t
- harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py:72 Nelson Siegel prices equal exp(-r t), r by the textbook formula
Guesses:
- the docstring example's clean output means a knot at 0 warns nothing [claude]
- flat_curve at freq 1 compounds once a year, from "freq equals compounding frequency" [claude]
- Nelson Siegel rates are continuous, as the nelson_siegel_zero_rate docstring says [claude]
