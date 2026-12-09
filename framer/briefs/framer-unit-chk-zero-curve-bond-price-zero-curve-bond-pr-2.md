# Brief: framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2
Proves: zero_curve_bond_price with default cpn 0, mat 1, face 100 prices at 100 times the one year zero price, and a 10 year coupon bond equals its discounted cash flows.
Oracle: doc-22: clean price of coupon bond using zero yields, computed by the discounted cash flow definition in the test
Break: sut/bond_pricing/zero_curve_bond_price.py:370 changed default cpn=0 to cpn=1
Fails: test_defaults_price_a_one_year_zero_coupon_bond
Message: assert 182.4341649025257 == 90.0 ± 9.0e-08
Pattern: harness/unit/checked_zero-curve-bond-price-zero-to-par/test_zero_to_par.py
Key lines:
- harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr_2.py:7-10 dcf_price, the textbook sum of discounted coupons and face
- harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr_2.py:23-25 defaults call, asserts not None and the 90.0 price
- harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr_2.py:37-39 flat 8 percent curve, 10 percent annual coupon
Guesses:
- with settle None and whole year maturity, accrued interest is 0, so clean equals the DCF price [claude]
