# Brief: framer-unit-chk-zero-curve-bond-price-make-zero-price-fu-2
Proves: make_zero_price_fun turns par yields at coupon dates, par knots off zero with max_maturity, and zero knots into textbook zero prices.
Oracle: doc-18: the function returns a function giving the zero price for any maturity
Break: sut/bond_pricing/zero_curve_bond_price.py:245 made the par_at_coupon_dates branch never run
Fails: test_par_at_coupon_dates_bootstrap_to_zero_prices
Message: AssertionError('No yield curve provided')
Pattern: harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py
Key lines:
- harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py:79 bootstrap, P_n = (1 - c_n sum P_i) / (1 + c_n)
- harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py:98 par at coupon dates match the bootstrap at 1, 2, 3
- harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py:113-115 knots from 1 with max_maturity 5 match, price at 5, one warning
- harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py:130 zero knots price as (1+z)^-t
Guesses:
- a warning, whatever its words, is due when knots skip zero. No doc says so, the code at line 235 does [claude]
- probes 237:13 T and F and mutmut_73 set aside as wording only, per the user's note in the bead notes [claude]
