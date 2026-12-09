# Brief: framer-unit-surv-simple-bonds-bond-price-breakup-1
Proves: left out, bond_price_breakup takes cpn=0, mat=1, yld=0 and freq=2, so all 4 default mutants at line 153 fail.
Oracle: char-6: bond_price_breakup at sut/bond_pricing/simple_bonds.py:153 keeps its current outcomes
Break: sut/bond_pricing/simple_bonds.py:153 set default freq=2 to freq=3
Fails: test_defaults_give_one_year_zero_coupon_semiannual
Message: assert 90.63139874458727 == 90.70294784580499
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_survivor_simple_bonds_bond_price_breakup_1.py:7-10 textbook price, cash flows discounted at yld/freq
- harness/unit/test_survivor_simple_bonds_bond_price_breakup_1.py:22-24 yld=0.1 alone prices a 1 year zero at 100/1.05^2, no accrued
- harness/unit/test_survivor_simple_bonds_bond_price_breakup_1.py:36-38 cpn=0.1 alone prices undiscounted at 110
Guesses:
- the defaults are intended, as the signature shows them [claude]
- cpn, mat and freq mutants checked by hand too, logs framer-unit-surv-simple-bonds-bond-price-breakup-1-mut.log to .3.log
