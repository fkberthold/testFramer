# Brief: framer-cap-e2e-runner
Proves: harness/run e2e installs pinned Hypothesis, runs property tests, and exits 0 with no tests. The generators reach yield 0, freq 12 and a coupon-date settle.
Oracle: none, capability
Break: sut/bond_pricing/simple_bonds.py:254 halved the coupon term
Fails: test_zero_yield_price_is_face_plus_coupons
Message: np.float64(110.00000000000001), 120.0
Pattern: harness/e2e/test_pattern.py
Key lines:
- harness/e2e/run:19 treats pytest exit 5, no tests, as a pass
- harness/support/generators/__init__.py:18-19 rate() draws its min, 0 and max often
- harness/support/generators/__init__.py:45 dated_bond moves settle off a coupon date or not
- harness/e2e/test_pattern.py:23 every one of 200 drawn bonds prices finite
- harness/e2e/test_pattern.py:36 zero yield price is face plus coupons
- harness/e2e/test_pattern.py:45-46 find() reaches yield 0 and freq 12
Guesses:
- coupon rates drawn from 0 to 20%, maturities to 30 years [claude]
- date mode settles off-coupon by 1 day to under one period [claude]
- pytest 9.2.0 pinned beside hypothesis 6.170.17, since the venv had no pytest [claude]
