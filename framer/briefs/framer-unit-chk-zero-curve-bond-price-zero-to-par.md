# Brief: framer-unit-chk-zero-curve-bond-price-zero-to-par
Proves: zero_to_par with no freq gives annual par yields, so freq=1 is the default, and freq 2 yields convert right.
Oracle: doc-24: zero_to_par converts zero curve to par yields, maturities 1/freq apart
Break: sut/bond_pricing/zero_curve_bond_price.py:75 default freq=1 changed to freq=2 (the survivor)
Fails: test_default_freq_is_annual
Message: assert [0.1052631578...1111111111112] == approx([0.052...56 ± 5.6e-10])
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/checked_zero-curve-bond-price-zero-to-par/test_zero_to_par.py:13 par yield definition freq*(1-P_n)/sum(P_1..P_n), computed in the test
- harness/unit/checked_zero-curve-bond-price-zero-to-par/test_zero_to_par.py:26-27 default freq call asserted against annual par yields
- harness/unit/checked_zero-curve-bond-price-zero-to-par/test_zero_to_par.py:40-42 zero yields at freq 2 turned to prices and asserted
Guesses:
- par yield follows Hull's c = m(1-d)/A with zero prices as discount factors [claude]
