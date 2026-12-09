# Brief: framer-unit-surv-simple-bonds-bond-price-1
Proves: bond_price keeps its defaults cpn=0, mat=1, yld=0, freq=2, each checked by leaving it out.
Oracle: char-8: bond_price at simple_bonds.py:270, 271 keeps its current outcomes
Break: sut/bond_pricing/simple_bonds.py:270 changed the mat default 1 to 2
Fails: test_default_coupon_and_maturity_are_zero_and_one_year
Message: assert 120.0 == 110.0
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_survivor_simple_bonds_bond_price_1.py:7-11 textbook semiannual bond price, computed in the test
- harness/unit/test_survivor_simple_bonds_bond_price_1.py:23 bond_price(yld=0.1) equals a one year zero at 5 percent a half
- harness/unit/test_survivor_simple_bonds_bond_price_1.py:35 bond_price(cpn=0.1) equals 110, face plus coupons at zero yield
- harness/unit/test_survivor_simple_bonds_bond_price_1.py:47-48 bond_price(cpn=0.1, mat=1, yld=0.1) equals the semiannual price
Guesses:
- with settle None and a whole year maturity, accrued is zero, so clean equals the coupon-date price [claude]
- each of the 4 mutants was applied by hand and failed the unit layer [claude]
